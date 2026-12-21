#!/usr/bin/env python3
"""App Store Connect release helper used by .github/workflows/ios-release.yml.

Subcommands:
  next-build-number  Print the next CFBundleVersion for a marketing version: the highest
                     build number App Store Connect already has for it plus one, or the
                     --fallback value when the app has no builds for that version yet.
  submit             Wait until an uploaded build finishes processing, attach it to the
                     editable App Store version for the marketing version (creating the
                     version if needed) and submit it for review through the
                     reviewSubmissions API. Anything that needs a human in App Store
                     Connect (no app record, incomplete listing metadata, a version that
                     is already in review or released) is written to the GitHub step
                     summary and exits 0 so the uploaded build stays green.

Only the Python standard library and the `openssl` CLI (for ES256 JWT signing) are used.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Optional

BASE_URL = "https://api.appstoreconnect.apple.com"
TOKEN_LIFETIME_SECONDS = 19 * 60  # Apple rejects tokens valid for more than 20 minutes.
TOKEN_REFRESH_MARGIN_SECONDS = 60
PAGE_LIMIT = 200

VALID = "VALID"
TERMINAL_FAILURE_STATES = {"FAILED", "INVALID"}

# appStoreVersion states whose build can still be changed.
EDITABLE_VERSION_STATES = {
    "PREPARE_FOR_SUBMISSION",
    "DEVELOPER_REJECTED",
    "REJECTED",
    "METADATA_REJECTED",
    "INVALID_BINARY",
    "READY_FOR_REVIEW",
}
# States where Apple is still working on the version; a new build must not touch it.
IN_FLIGHT_VERSION_STATES = {
    "WAITING_FOR_REVIEW",
    "IN_REVIEW",
    "WAITING_FOR_EXPORT_COMPLIANCE",
    "PENDING_APPLE_RELEASE",
    "PENDING_DEVELOPER_RELEASE",
    "PROCESSING_FOR_DISTRIBUTION",
}
# States meaning this marketing version has shipped and cannot take another build.
RELEASED_VERSION_STATES = {"ACCEPTED", "READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_VERSION"}

OPEN_SUBMISSION_STATES = ("READY_FOR_REVIEW", "WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES")

# ASC answers in this range during version/attach/submit mean "a human must finish the listing",
# not a broken pipeline. Auth (401/403) and server errors stay hard failures.
RECOVERABLE_STATUSES = {400, 404, 409, 422}

FIRST_LISTING_CHECKLIST = (
    "App Information: name, subtitle, primary category, privacy policy URL",
    "Version Information: description, keywords, support URL, screenshots for every required device size",
    "Age Rating questionnaire",
    "App Review Information: contact name, phone, email (and demo account if sign-in is needed)",
    "App Privacy: data collection answers (Siddur collects nothing; answer accordingly)",
    "Pricing and Availability: price tier and territories",
)

Transport = Callable[[str, str, "dict[str, str]", "Optional[bytes]"], "tuple[int, bytes]"]


def log(message: str) -> None:
    print(message, file=sys.stderr, flush=True)


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_to_raw_signature(der: bytes, coordinate_size: int = 32) -> bytes:
    """Convert a DER-encoded ECDSA signature (SEQUENCE of two INTEGERs) to r||s."""
    if not der or der[0] != 0x30:
        raise ValueError("not a DER SEQUENCE")
    offset = 2
    if der[1] & 0x80:
        offset += der[1] & 0x7F
    parts: list[bytes] = []
    for _ in range(2):
        if der[offset] != 0x02:
            raise ValueError("expected DER INTEGER")
        length = der[offset + 1]
        value = der[offset + 2 : offset + 2 + length].lstrip(b"\x00")
        if len(value) > coordinate_size:
            raise ValueError("integer too large for curve")
        parts.append(value.rjust(coordinate_size, b"\x00"))
        offset += 2 + length
    return b"".join(parts)


def sign_es256(private_key_pem: str, message: bytes) -> bytes:
    """Sign with the P-256 private key using the openssl CLI; returns the 64-byte r||s."""
    with tempfile.TemporaryDirectory() as directory:
        key_path = os.path.join(directory, "key.p8")
        fd = os.open(key_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as handle:
            handle.write(private_key_pem.strip() + "\n")
        result = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key_path],
            input=message,
            capture_output=True,
            check=False,
        )
    if result.returncode != 0:
        raise RuntimeError(f"openssl failed to sign the JWT: {result.stderr.decode(errors='replace').strip()}")
    return der_to_raw_signature(result.stdout)


def load_private_key(key_path: str | None, key_content: str | None) -> str:
    if key_path:
        with open(key_path, encoding="utf-8") as handle:
            key_content = handle.read()
    if not key_content:
        raise SystemExit("App Store Connect private key missing: pass --key-path or set ASC_PRIVATE_KEY_P8.")
    key_content = key_content.strip()
    if "-----BEGIN" not in key_content:
        # Accept the .p8 stored as base64 (a common way to paste it into a secret).
        try:
            key_content = base64.b64decode(key_content, validate=True).decode("utf-8").strip()
        except (ValueError, UnicodeDecodeError) as error:
            raise SystemExit("ASC private key is neither PEM nor base64-encoded PEM.") from error
    return key_content


@dataclass
class ASCAuth:
    key_id: str
    issuer_id: str
    private_key_pem: str
    clock: Callable[[], float] = time.time
    _token: str | None = field(default=None, init=False, repr=False)
    _expires_at: float = field(default=0.0, init=False, repr=False)

    def token(self) -> str:
        now = self.clock()
        if self._token is None or now >= self._expires_at - TOKEN_REFRESH_MARGIN_SECONDS:
            issued_at = int(now)
            expires_at = issued_at + TOKEN_LIFETIME_SECONDS
            self._token = self.make_jwt(issued_at, expires_at)
            self._expires_at = expires_at
        return self._token

    def make_jwt(self, issued_at: int, expires_at: int) -> str:
        header = {"alg": "ES256", "kid": self.key_id, "typ": "JWT"}
        claims = {"iss": self.issuer_id, "iat": issued_at, "exp": expires_at, "aud": "appstoreconnect-v1"}
        signing_input = b".".join(
            b64url(json.dumps(part, separators=(",", ":"), sort_keys=True).encode()).encode()
            for part in (header, claims)
        )
        signature = sign_es256(self.private_key_pem, signing_input)
        return f"{signing_input.decode()}.{b64url(signature)}"


def format_asc_error(error: dict[str, object]) -> str:
    code = str(error.get("code", "")).strip()
    title = str(error.get("title", "")).strip()
    detail = str(error.get("detail", "")).strip()
    text = f"**{code}** {title}".strip()
    return f"{text} — {detail}" if detail else text


class ASCError(Exception):
    """An App Store Connect API response with a 4xx/5xx status."""

    def __init__(self, method: str, url: str, status: int, body: bytes):
        self.method = method
        self.url = url
        self.status = status
        self.errors: list[dict[str, object]] = []
        self.raw_body = body.decode("utf-8", errors="replace")
        try:
            payload = json.loads(self.raw_body) if body else {}
        except json.JSONDecodeError:
            payload = {}
        if isinstance(payload, dict) and isinstance(payload.get("errors"), list):
            self.errors = [error for error in payload["errors"] if isinstance(error, dict)]
        super().__init__(f"{method} {url} -> HTTP {status}")

    def markdown(self) -> str:
        path = urllib.parse.urlsplit(self.url).path
        lines = [f"`{self.method} {path}` returned HTTP {self.status}.", ""]
        if self.errors:
            for error in self.errors:
                lines.append("- " + format_asc_error(error))
                # reviewSubmissions failures list the individual missing items per resource here.
                associated = error.get("associatedErrors")
                if isinstance(associated, dict):
                    for sub_errors in associated.values():
                        for sub_error in sub_errors if isinstance(sub_errors, list) else []:
                            if isinstance(sub_error, dict):
                                lines.append("  - " + format_asc_error(sub_error))
        elif self.raw_body:
            lines.append("```")
            lines.append(self.raw_body[:2000])
            lines.append("```")
        return "\n".join(lines)


def urllib_transport(method: str, url: str, headers: dict[str, str], body: bytes | None) -> tuple[int, bytes]:
    request = urllib.request.Request(url, data=body, method=method, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


class ASCClient:
    def __init__(
        self,
        auth: ASCAuth,
        transport: Transport = urllib_transport,
        base_url: str = BASE_URL,
        sleep: Callable[[float], None] = time.sleep,
        clock: Callable[[], float] = time.time,
        max_attempts: int = 4,
    ):
        self.auth = auth
        self.transport = transport
        self.base_url = base_url
        self.sleep = sleep
        self.clock = clock
        self.max_attempts = max_attempts

    def request(
        self,
        method: str,
        path: str,
        params: dict[str, str] | None = None,
        body: dict[str, object] | None = None,
    ) -> dict[str, object]:
        url = path if path.startswith("http") else f"{self.base_url}{path}"
        if params:
            url += ("&" if "?" in url else "?") + urllib.parse.urlencode(params)
        headers = {"Authorization": f"Bearer {self.auth.token()}", "Accept": "application/json"}
        data = None
        if body is not None:
            headers["Content-Type"] = "application/json"
            data = json.dumps(body).encode()

        attempt = 0
        while True:
            attempt += 1
            try:
                status, raw = self.transport(method, url, headers, data)
            except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
                if attempt >= self.max_attempts:
                    raise
                log(f"Network error talking to App Store Connect ({error}); retrying.")
                self.sleep(2**attempt)
                continue
            if status >= 500 and attempt < self.max_attempts:
                log(f"App Store Connect returned HTTP {status}; retrying.")
                self.sleep(2**attempt)
                continue
            if status >= 400:
                raise ASCError(method, url, status, raw)
            if not raw:
                return {}
            parsed = json.loads(raw)
            return parsed if isinstance(parsed, dict) else {}

    def get_all(self, path: str, params: dict[str, str] | None = None) -> list[dict[str, object]]:
        params = {"limit": str(PAGE_LIMIT), **(params or {})}
        items: list[dict[str, object]] = []
        payload = self.request("GET", path, params)
        while True:
            data = payload.get("data", [])
            items.extend(item for item in data if isinstance(item, dict))
            links = payload.get("links")
            next_url = links.get("next") if isinstance(links, dict) else None
            if not next_url:
                return items
            if not str(next_url).startswith(f"{self.base_url}/"):
                raise RuntimeError(f"Refusing to follow pagination link off the API host: {next_url}")
            payload = self.request("GET", str(next_url))


class GracefulStop(Exception):
    """The pipeline cannot go further without a human; report and exit 0."""

    def __init__(self, title: str, details: str, next_steps: list[str] | None = None):
        super().__init__(title)
        self.title = title
        self.details = details
        self.next_steps = next_steps or []


class BuildProcessingFailed(Exception):
    pass


class BuildTimeout(Exception):
    pass


def attributes(resource: dict[str, object]) -> dict[str, object]:
    value = resource.get("attributes")
    return value if isinstance(value, dict) else {}


def parse_build_number(version: object) -> int | None:
    match = re.match(r"\d+", str(version).strip())
    return int(match.group(0)) if match else None


def find_app(client: ASCClient, bundle_id: str) -> dict[str, object] | None:
    apps = client.get_all("/v1/apps", {"filter[bundleId]": bundle_id})
    for app in apps:
        if attributes(app).get("bundleId") == bundle_id:
            return app
    return None


def highest_build_number(client: ASCClient, app_id: str, marketing_version: str) -> int | None:
    builds = client.get_all(
        "/v1/builds",
        {
            "filter[app]": app_id,
            "filter[preReleaseVersion.version]": marketing_version,
            "fields[builds]": "version,processingState",
            "sort": "-version",
        },
    )
    numbers = [number for number in (parse_build_number(attributes(b).get("version")) for b in builds) if number is not None]
    return max(numbers) if numbers else None


def wait_for_build(
    client: ASCClient,
    app_id: str,
    marketing_version: str,
    build_number: str,
    timeout_seconds: float,
    poll_seconds: float,
) -> dict[str, object]:
    clock, sleep = client.clock, client.sleep
    deadline = clock() + timeout_seconds
    last_state = "not visible yet"
    while True:
        builds = client.get_all(
            "/v1/builds",
            {
                "filter[app]": app_id,
                "filter[preReleaseVersion.version]": marketing_version,
                "filter[version]": build_number,
                "fields[builds]": "version,processingState,uploadedDate,expired",
            },
        )
        matching = [b for b in builds if str(attributes(b).get("version")) == str(build_number)]
        if matching:
            build = matching[0]
            state = str(attributes(build).get("processingState", "UNKNOWN"))
            last_state = state
            if state == VALID:
                return build
            if state in TERMINAL_FAILURE_STATES:
                raise BuildProcessingFailed(
                    f"Build {marketing_version} ({build_number}) finished processing as {state}. "
                    "Check the build in App Store Connect → TestFlight for Apple's reason."
                )
        remaining = deadline - clock()
        if remaining <= 0:
            raise BuildTimeout(
                f"Build {marketing_version} ({build_number}) was still '{last_state}' after "
                f"{int(timeout_seconds // 60)} minutes."
            )
        log(f"Build {marketing_version} ({build_number}): {last_state}; checking again in {int(poll_seconds)}s.")
        sleep(min(poll_seconds, remaining))


def version_state(version: dict[str, object]) -> str:
    attrs = attributes(version)
    return str(attrs.get("appVersionState") or attrs.get("appStoreState") or "UNKNOWN")


def find_or_create_version(client: ASCClient, app_id: str, marketing_version: str) -> tuple[dict[str, object], bool]:
    versions = client.get_all(
        f"/v1/apps/{app_id}/appStoreVersions",
        {"filter[platform]": "IOS", "filter[versionString]": marketing_version},
    )
    versions = [v for v in versions if attributes(v).get("versionString") == marketing_version]
    if versions:
        version = versions[0]
        state = version_state(version)
        if state in EDITABLE_VERSION_STATES:
            return version, False
        if state in IN_FLIGHT_VERSION_STATES:
            raise GracefulStop(
                f"Version {marketing_version} is already {state.replace('_', ' ').lower()}",
                f"App Store version {marketing_version} is in state `{state}`, so this run did not change "
                "its build. The new build is available in TestFlight.",
                [
                    "Let the current review finish, or remove the version from review in App Store Connect "
                    "and re-run this workflow to attach the newest build."
                ],
            )
        if state in RELEASED_VERSION_STATES:
            raise GracefulStop(
                f"Version {marketing_version} has already been released",
                f"App Store version {marketing_version} is in state `{state}`. The new build was uploaded "
                "and is available in TestFlight, but a released version cannot take another build.",
                [
                    "Bump `MARKETING_VERSION` in `project.yml`, run `xcodegen generate`, and merge; "
                    "the next run will create the new App Store version and submit it."
                ],
            )
        raise GracefulStop(
            f"Version {marketing_version} is in an unexpected state",
            f"App Store version {marketing_version} is in state `{state}`, which this script does not handle.",
            ["Attach the build and submit manually in App Store Connect."],
        )

    created = client.request(
        "POST",
        "/v1/appStoreVersions",
        body={
            "data": {
                "type": "appStoreVersions",
                "attributes": {"platform": "IOS", "versionString": marketing_version},
                "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
            }
        },
    )
    version = created.get("data")
    if not isinstance(version, dict):
        raise RuntimeError("App Store Connect did not return the created appStoreVersion.")
    return version, True


def attach_build(client: ASCClient, version_id: str, build_id: str) -> None:
    client.request(
        "PATCH",
        f"/v1/appStoreVersions/{version_id}",
        body={
            "data": {
                "type": "appStoreVersions",
                "id": version_id,
                "relationships": {"build": {"data": {"type": "builds", "id": build_id}}},
            }
        },
    )


def submission_has_version(client: ASCClient, submission_id: str, version_id: str) -> bool:
    items = client.get_all(f"/v1/reviewSubmissions/{submission_id}/items", {"include": "appStoreVersion"})
    for item in items:
        relationships = item.get("relationships")
        if not isinstance(relationships, dict):
            continue
        version = relationships.get("appStoreVersion")
        data = version.get("data") if isinstance(version, dict) else None
        if isinstance(data, dict) and data.get("id") == version_id:
            return True
    return False


def submit_for_review(client: ASCClient, app_id: str, version_id: str) -> str:
    open_submissions = client.get_all(
        f"/v1/apps/{app_id}/reviewSubmissions",
        {"filter[platform]": "IOS", "filter[state]": ",".join(OPEN_SUBMISSION_STATES)},
    )
    submission_id: str | None = None
    for submission in open_submissions:
        state = str(attributes(submission).get("state"))
        if state == "READY_FOR_REVIEW":
            submission_id = str(submission["id"])
            break
        raise GracefulStop(
            f"A review submission is already {state.replace('_', ' ').lower()}",
            f"Review submission `{submission['id']}` is in state `{state}`. The build was attached to the "
            "App Store version but not submitted again.",
            ["Wait for Apple to finish with the current submission, or cancel it in App Store Connect and re-run."],
        )

    if submission_id is None:
        created = client.request(
            "POST",
            "/v1/reviewSubmissions",
            body={
                "data": {
                    "type": "reviewSubmissions",
                    "attributes": {"platform": "IOS"},
                    "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
                }
            },
        )
        data = created.get("data")
        if not isinstance(data, dict):
            raise RuntimeError("App Store Connect did not return the created reviewSubmission.")
        submission_id = str(data["id"])
        log(f"Created review submission {submission_id}.")
    else:
        log(f"Reusing open review submission {submission_id}.")

    if not submission_has_version(client, submission_id, version_id):
        client.request(
            "POST",
            "/v1/reviewSubmissionItems",
            body={
                "data": {
                    "type": "reviewSubmissionItems",
                    "relationships": {
                        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": submission_id}},
                        "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}},
                    },
                }
            },
        )

    client.request(
        "PATCH",
        f"/v1/reviewSubmissions/{submission_id}",
        body={"data": {"type": "reviewSubmissions", "id": submission_id, "attributes": {"submitted": True}}},
    )
    return submission_id


class StepSummary:
    def __init__(self, path: str | None = None):
        self.path = path if path is not None else os.environ.get("GITHUB_STEP_SUMMARY")

    def write(self, markdown: str) -> None:
        log(markdown)
        if self.path:
            with open(self.path, "a", encoding="utf-8") as handle:
                handle.write(markdown.rstrip() + "\n\n")


def report_graceful_stop(summary: StepSummary, stop: GracefulStop, marketing_version: str, build_number: str) -> None:
    lines = [
        f"## ⚠️ Manual step needed in App Store Connect: {stop.title}",
        "",
        f"Build **{marketing_version} ({build_number})** was uploaded successfully and will appear in TestFlight.",
        "",
        stop.details,
    ]
    if stop.next_steps:
        lines += ["", "**Next steps**", ""]
        lines += [f"1. {step}" for step in stop.next_steps]
    summary.write("\n".join(lines))
    log(f"::warning title=App Store submission skipped::{stop.title}")


def build_client(args: argparse.Namespace) -> ASCClient:
    key_id = args.key_id or os.environ.get("ASC_KEY_ID")
    issuer_id = args.issuer_id or os.environ.get("ASC_ISSUER_ID")
    if not key_id or not issuer_id:
        raise SystemExit("ASC_KEY_ID and ASC_ISSUER_ID are required (flags or environment).")
    key_path = args.key_path or os.environ.get("ASC_PRIVATE_KEY_PATH")
    private_key = load_private_key(key_path, os.environ.get("ASC_PRIVATE_KEY_P8"))
    base_url = os.environ.get("ASC_API_BASE_URL", BASE_URL)
    return ASCClient(ASCAuth(key_id, issuer_id, private_key), base_url=base_url)


def cmd_next_build_number(args: argparse.Namespace, client: ASCClient | None = None) -> int:
    client = client or build_client(args)
    fallback = int(args.fallback)
    app = find_app(client, args.bundle_id)
    if app is None:
        log(f"No App Store Connect app record for {args.bundle_id} yet; using fallback build number {fallback}.")
        print(fallback)
        return 0
    highest = highest_build_number(client, str(app["id"]), args.marketing_version)
    if highest is None:
        log(f"No builds for {args.marketing_version} yet; using fallback build number {fallback}.")
        print(fallback)
        return 0
    log(f"Highest existing build for {args.marketing_version} is {highest}; next is {highest + 1}.")
    print(highest + 1)
    return 0


def metadata_rejection(error: ASCError, marketing_version: str, build_number: str) -> GracefulStop:
    checklist = "\n".join(f"- [ ] {item}" for item in FIRST_LISTING_CHECKLIST)
    return GracefulStop(
        "App Store Connect rejected the submission",
        "App Store Connect returned the error below. For a first release this usually means the store "
        f"listing is not complete yet.\n\n{error.markdown()}\n\n"
        f"Typical first-time listing items to finish (see `docs/appstore/listing.md`):\n\n{checklist}",
        [
            f"Complete the missing items for version {marketing_version} in App Store Connect.",
            f"Re-run this workflow with build number {build_number}, or press **Add for Review** in App Store "
            "Connect (the build is already attached if the attach step succeeded).",
        ],
    )


def run_submission(client: ASCClient, args: argparse.Namespace) -> str:
    """Attach the uploaded build and submit it. Returns the success summary markdown."""
    bundle_id = args.bundle_id
    marketing_version = args.marketing_version
    build_number = str(args.build_number)

    app = find_app(client, bundle_id)
    if app is None:
        raise GracefulStop(
            "No app record exists yet",
            f"App Store Connect has no app with bundle ID `{bundle_id}`, so the build could not be attached "
            "to a version.",
            [
                "In App Store Connect → My Apps → **+** → New App: platform iOS, name \"Siddur\", "
                f"bundle ID `{bundle_id}`, SKU `siddur-ios`, primary language English.",
                "Re-run this workflow (or merge again); it will attach the build and submit it.",
            ],
        )
    app_id = str(app["id"])
    log(f"App {attributes(app).get('name')} ({app_id}) found for {bundle_id}.")

    try:
        build = wait_for_build(
            client,
            app_id,
            marketing_version,
            build_number,
            timeout_seconds=args.timeout_minutes * 60,
            poll_seconds=args.poll_seconds,
        )
    except BuildTimeout as error:
        raise GracefulStop(
            "Build is still processing",
            f"{error} App Store Connect sometimes needs longer than that.",
            [
                "Once the build shows as ready in TestFlight, re-run this workflow with the same build number, "
                "or attach it to the version and submit manually."
            ],
        ) from error
    build_id = str(build["id"])
    log(f"Build {marketing_version} ({build_number}) is {VALID} (id {build_id}).")

    try:
        version, created = find_or_create_version(client, app_id, marketing_version)
        version_id = str(version["id"])
        log(("Created" if created else "Using") + f" App Store version {marketing_version} (id {version_id}).")
        attach_build(client, version_id, build_id)
        log(f"Attached build {build_id} to version {version_id}.")
        if not args.submit:
            return (
                f"## ✅ Build {marketing_version} ({build_number}) attached to App Store version "
                f"{marketing_version}\n\nReview submission was skipped (`submit_for_review` is off)."
            )
        submission_id = submit_for_review(client, app_id, version_id)
    except ASCError as error:
        if error.status in RECOVERABLE_STATUSES:
            raise metadata_rejection(error, marketing_version, build_number) from error
        raise

    return (
        f"## 🚀 Submitted {marketing_version} ({build_number}) for App Store review\n\n"
        f"Review submission `{submission_id}` is now waiting for review. Track it in App Store Connect → "
        "My Apps → Siddur → App Store."
    )


def cmd_submit(args: argparse.Namespace, client: ASCClient | None = None, summary: StepSummary | None = None) -> int:
    client = client or build_client(args)
    summary = summary or StepSummary()
    try:
        success = run_submission(client, args)
    except GracefulStop as stop:
        report_graceful_stop(summary, stop, args.marketing_version, str(args.build_number))
        return 0
    except BuildProcessingFailed as error:
        summary.write(f"## ❌ Build processing failed\n\n{error}")
        log(f"::error title=Build processing failed::{error}")
        return 1
    except ASCError as error:
        summary.write(f"## ❌ App Store Connect API error\n\n{error.markdown()}")
        log(f"::error title=App Store Connect API error::{error}")
        return 1
    summary.write(success)
    return 0


def add_auth_arguments(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--key-id", help="App Store Connect API key ID (or ASC_KEY_ID)")
    parser.add_argument("--issuer-id", help="App Store Connect API issuer ID (or ASC_ISSUER_ID)")
    parser.add_argument("--key-path", help="Path to the .p8 private key (or ASC_PRIVATE_KEY_PATH / ASC_PRIVATE_KEY_P8)")
    parser.add_argument("--bundle-id", default="com.rowshr.siddur")
    parser.add_argument("--marketing-version", required=True, help="CFBundleShortVersionString, e.g. 1.0.0")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    subparsers = parser.add_subparsers(dest="command", required=True)

    next_parser = subparsers.add_parser("next-build-number", help="print the next CFBundleVersion")
    add_auth_arguments(next_parser)
    next_parser.add_argument("--fallback", required=True, type=int, help="build number to use when none exist yet")
    next_parser.set_defaults(func=cmd_next_build_number)

    submit_parser = subparsers.add_parser("submit", help="attach the processed build and submit for review")
    add_auth_arguments(submit_parser)
    submit_parser.add_argument("--build-number", required=True, help="CFBundleVersion that was uploaded")
    submit_parser.add_argument("--timeout-minutes", type=float, default=45.0)
    submit_parser.add_argument("--poll-seconds", type=float, default=30.0)
    submit_parser.add_argument(
        "--no-submit",
        dest="submit",
        action="store_false",
        help="attach the build to the App Store version but do not create a review submission",
    )
    submit_parser.set_defaults(func=cmd_submit)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
