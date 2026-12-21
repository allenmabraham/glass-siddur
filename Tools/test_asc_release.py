"""Unit tests for Tools/asc_release.py.

Run with:  python3 -m unittest discover -s Tools -p 'test_*.py' -v
HTTP is replaced by an in-memory transport; JWT signing uses a throwaway P-256 key
generated with openssl and is verified with openssl too.
"""

from __future__ import annotations

import argparse
import base64
import contextlib
import io
import json
import os
import subprocess
import tempfile
import unittest
import urllib.parse
from pathlib import Path

import asc_release

Response = tuple[int, dict[str, object]]

APP = {"type": "apps", "id": "app-1", "attributes": {"bundleId": "com.rowshr.siddur", "name": "Siddur"}}
APPS_FOUND: Response = (200, {"data": [APP]})
APPS_EMPTY: Response = (200, {"data": []})


def build(version: str, state: str, build_id: str = "build-1") -> dict[str, object]:
    return {"type": "builds", "id": build_id, "attributes": {"version": version, "processingState": state}}


def app_store_version(version_id: str, version_string: str, state: str) -> dict[str, object]:
    return {
        "type": "appStoreVersions",
        "id": version_id,
        "attributes": {"versionString": version_string, "appVersionState": state, "platform": "IOS"},
    }


class FakeTransport:
    """Serves queued (status, json) responses per (METHOD, path) and records every call."""

    def __init__(self) -> None:
        self.routes: dict[tuple[str, str], list[Response]] = {}
        self.calls: list[dict[str, object]] = []

    def add(self, method: str, path: str, *responses: Response) -> None:
        self.routes.setdefault((method, path), []).extend(responses)

    def __call__(self, method: str, url: str, headers: dict[str, str], body: bytes | None) -> tuple[int, bytes]:
        parts = urllib.parse.urlsplit(url)
        params = dict(urllib.parse.parse_qsl(parts.query))
        self.calls.append(
            {"method": method, "path": parts.path, "params": params, "body": json.loads(body) if body else None,
             "headers": headers}
        )
        queue = self.routes.get((method, parts.path))
        if not queue:
            raise AssertionError(f"unexpected request {method} {parts.path}?{parts.query}")
        status, payload = queue.pop(0) if len(queue) > 1 else queue[0]
        return status, json.dumps(payload).encode()

    def calls_to(self, method: str, path: str) -> list[dict[str, object]]:
        return [call for call in self.calls if call["method"] == method and call["path"] == path]


class FakeClock:
    def __init__(self, start: float = 1_700_000_000.0) -> None:
        self.now = start
        self.sleeps: list[float] = []

    def time(self) -> float:
        return self.now

    def sleep(self, seconds: float) -> None:
        self.sleeps.append(seconds)
        self.now += seconds


def make_client(transport: FakeTransport, clock: FakeClock | None = None) -> asc_release.ASCClient:
    auth = asc_release.ASCAuth("KEYID", "issuer-uuid", "unused")
    auth.token = lambda: "test-token"  # type: ignore[method-assign]
    clock = clock or FakeClock()
    return asc_release.ASCClient(auth, transport=transport, sleep=clock.sleep, clock=clock.time)


def submit_args(**overrides: object) -> argparse.Namespace:
    values: dict[str, object] = {
        "bundle_id": "com.rowshr.siddur",
        "marketing_version": "1.0.0",
        "build_number": "7",
        "timeout_minutes": 1.0,
        "poll_seconds": 10.0,
        "submit": True,
    }
    values.update(overrides)
    return argparse.Namespace(**values)


class QuietTestCase(unittest.TestCase):
    """Swallows the script's stderr logging so `::warning::` lines never reach the CI log parser."""

    def setUp(self) -> None:
        super().setUp()
        redirect = contextlib.redirect_stderr(io.StringIO())
        redirect.__enter__()
        self.addCleanup(redirect.__exit__, None, None, None)


class SummarySink(asc_release.StepSummary):
    def __init__(self) -> None:
        super().__init__(path="")
        self.text = ""

    def write(self, markdown: str) -> None:
        self.text += markdown + "\n"


class JWTTests(QuietTestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tmp = tempfile.TemporaryDirectory()
        ec_key = Path(cls.tmp.name, "ec.pem")
        cls.p8 = Path(cls.tmp.name, "AuthKey.p8")
        cls.pub = Path(cls.tmp.name, "pub.pem")
        subprocess.run(["openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", ec_key], check=True)
        subprocess.run(["openssl", "pkcs8", "-topk8", "-nocrypt", "-in", ec_key, "-out", cls.p8], check=True)
        subprocess.run(["openssl", "ec", "-in", ec_key, "-pubout", "-out", cls.pub], check=True, capture_output=True)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.tmp.cleanup()

    @staticmethod
    def b64url_decode(text: str) -> bytes:
        return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))

    @staticmethod
    def raw_to_der(raw: bytes) -> bytes:
        def integer(value: bytes) -> bytes:
            value = value.lstrip(b"\x00") or b"\x00"
            if value[0] & 0x80:
                value = b"\x00" + value
            return b"\x02" + bytes([len(value)]) + value

        body = integer(raw[:32]) + integer(raw[32:])
        return b"\x30" + bytes([len(body)]) + body

    def test_jwt_has_apple_header_and_claims_and_verifies(self) -> None:
        auth = asc_release.ASCAuth("ABC123DEFG", "57246542-96fe-1a63-e053-0824d011072a", self.p8.read_text())
        token = auth.make_jwt(issued_at=1_700_000_000, expires_at=1_700_001_140)
        header_b64, claims_b64, signature_b64 = token.split(".")

        self.assertEqual(json.loads(self.b64url_decode(header_b64)), {"alg": "ES256", "kid": "ABC123DEFG", "typ": "JWT"})
        self.assertEqual(
            json.loads(self.b64url_decode(claims_b64)),
            {"aud": "appstoreconnect-v1", "exp": 1_700_001_140, "iat": 1_700_000_000,
             "iss": "57246542-96fe-1a63-e053-0824d011072a"},
        )
        signature = self.b64url_decode(signature_b64)
        self.assertEqual(len(signature), 64)

        der_path = Path(self.tmp.name, "sig.der")
        der_path.write_bytes(self.raw_to_der(signature))
        verify = subprocess.run(
            ["openssl", "dgst", "-sha256", "-verify", self.pub, "-signature", der_path],
            input=f"{header_b64}.{claims_b64}".encode(),
            capture_output=True,
        )
        self.assertEqual(verify.returncode, 0, verify.stderr.decode())

    def test_token_is_cached_until_close_to_expiry(self) -> None:
        clock = FakeClock()
        auth = asc_release.ASCAuth("KEY", "ISS", self.p8.read_text(), clock=clock.time)
        first = auth.token()
        clock.now += 60
        self.assertEqual(auth.token(), first)
        clock.now += asc_release.TOKEN_LIFETIME_SECONDS
        self.assertNotEqual(auth.token(), first)

    def test_der_to_raw_strips_leading_zero_and_pads_short_integers(self) -> None:
        r = b"\x00" + b"\xff" * 32  # high bit set, so DER needs the leading zero
        s = b"\x01\x02"  # short integer must be left-padded
        der = b"\x30" + bytes([4 + len(r) + len(s)]) + b"\x02" + bytes([len(r)]) + r + b"\x02" + bytes([len(s)]) + s
        raw = asc_release.der_to_raw_signature(der)
        self.assertEqual(raw, b"\xff" * 32 + b"\x00" * 30 + b"\x01\x02")

    def test_load_private_key_accepts_base64_encoded_pem(self) -> None:
        pem = self.p8.read_text()
        encoded = base64.b64encode(pem.encode()).decode()
        self.assertEqual(asc_release.load_private_key(None, encoded), pem.strip())
        self.assertEqual(asc_release.load_private_key(str(self.p8), None), pem.strip())


class ClientTests(QuietTestCase):
    def test_get_all_follows_next_links_and_sends_bearer_token(self) -> None:
        transport = FakeTransport()
        transport.add(
            "GET", "/v1/builds",
            (200, {"data": [build("1", "VALID", "b1")], "links": {"next": "https://api.appstoreconnect.apple.com/v1/builds?cursor=x"}}),
            (200, {"data": [build("2", "VALID", "b2")]}),
        )
        client = make_client(transport)
        items = client.get_all("/v1/builds", {"filter[app]": "app-1"})
        self.assertEqual([item["id"] for item in items], ["b1", "b2"])
        self.assertEqual(transport.calls[0]["params"], {"limit": "200", "filter[app]": "app-1"})
        self.assertEqual(transport.calls[0]["headers"]["Authorization"], "Bearer test-token")

    def test_pagination_refuses_links_off_the_api_host(self) -> None:
        transport = FakeTransport()
        transport.add(
            "GET", "/v1/builds",
            (200, {"data": [build("1", "VALID", "b1")], "links": {"next": "https://evil.example.com/v1/builds?cursor=x"}}),
        )
        with self.assertRaises(RuntimeError):
            make_client(transport).get_all("/v1/builds")
        self.assertEqual(len(transport.calls), 1)

    def test_server_errors_are_retried_then_raised(self) -> None:
        transport = FakeTransport()
        transport.add("GET", "/v1/apps", (503, {"errors": [{"status": "503", "title": "Unavailable"}]}))
        clock = FakeClock()
        client = make_client(transport, clock)
        with self.assertRaises(asc_release.ASCError) as raised:
            client.request("GET", "/v1/apps")
        self.assertEqual(raised.exception.status, 503)
        self.assertEqual(len(transport.calls), 4)
        self.assertEqual(clock.sleeps, [2, 4, 8])


class NextBuildNumberTests(QuietTestCase):
    def run_command(self, transport: FakeTransport, fallback: int = 100) -> str:
        args = argparse.Namespace(bundle_id="com.rowshr.siddur", marketing_version="1.0.0", fallback=fallback)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(asc_release.cmd_next_build_number(args, client=make_client(transport)), 0)
        return out.getvalue().strip()

    def test_returns_highest_existing_plus_one(self) -> None:
        transport = FakeTransport()
        transport.add("GET", "/v1/apps", APPS_FOUND)
        transport.add(
            "GET", "/v1/builds",
            (200, {"data": [build("3", "VALID"), build("12", "PROCESSING"), build("7", "VALID"), build("beta", "VALID")]}),
        )
        self.assertEqual(self.run_command(transport), "13")
        params = transport.calls_to("GET", "/v1/builds")[0]["params"]
        self.assertEqual(params["filter[app]"], "app-1")
        self.assertEqual(params["filter[preReleaseVersion.version]"], "1.0.0")

    def test_falls_back_when_no_builds_exist_for_version(self) -> None:
        transport = FakeTransport()
        transport.add("GET", "/v1/apps", APPS_FOUND)
        transport.add("GET", "/v1/builds", (200, {"data": []}))
        self.assertEqual(self.run_command(transport, fallback=42), "42")

    def test_falls_back_when_app_record_is_missing(self) -> None:
        transport = FakeTransport()
        transport.add("GET", "/v1/apps", APPS_EMPTY)
        self.assertEqual(self.run_command(transport, fallback=42), "42")
        self.assertEqual(transport.calls_to("GET", "/v1/builds"), [])


class WaitForBuildTests(QuietTestCase):
    def wait(self, transport: FakeTransport, clock: FakeClock, timeout: float = 600) -> dict[str, object]:
        return asc_release.wait_for_build(
            make_client(transport, clock), "app-1", "1.0.0", "7", timeout_seconds=timeout, poll_seconds=30
        )

    def test_polls_until_valid(self) -> None:
        transport = FakeTransport()
        transport.add(
            "GET", "/v1/builds",
            (200, {"data": []}),
            (200, {"data": [build("7", "PROCESSING")]}),
            (200, {"data": [build("7", "VALID", "build-7")]}),
        )
        clock = FakeClock()
        result = self.wait(transport, clock)
        self.assertEqual(result["id"], "build-7")
        self.assertEqual(clock.sleeps, [30, 30])
        self.assertEqual(transport.calls[0]["params"]["filter[version]"], "7")

    def test_fails_when_processing_ends_invalid(self) -> None:
        transport = FakeTransport()
        transport.add("GET", "/v1/builds", (200, {"data": [build("7", "INVALID")]}))
        with self.assertRaises(asc_release.BuildProcessingFailed):
            self.wait(transport, FakeClock())

    def test_times_out(self) -> None:
        transport = FakeTransport()
        transport.add("GET", "/v1/builds", (200, {"data": [build("7", "PROCESSING")]}))
        clock = FakeClock()
        with self.assertRaises(asc_release.BuildTimeout):
            self.wait(transport, clock, timeout=90)
        self.assertEqual(clock.sleeps, [30, 30, 30])


class SubmitTests(QuietTestCase):
    def setUp(self) -> None:
        super().setUp()
        self.transport = FakeTransport()
        self.summary = SummarySink()
        self.transport.add("GET", "/v1/apps", APPS_FOUND)
        self.transport.add("GET", "/v1/builds", (200, {"data": [build("7", "VALID", "build-7")]}))

    def run_submit(self, **overrides: object) -> int:
        return asc_release.cmd_submit(submit_args(**overrides), client=make_client(self.transport), summary=self.summary)

    def test_creates_version_attaches_build_and_submits(self) -> None:
        self.transport.add("GET", "/v1/apps/app-1/appStoreVersions", (200, {"data": []}))
        self.transport.add("POST", "/v1/appStoreVersions", (201, {"data": app_store_version("ver-1", "1.0.0", "PREPARE_FOR_SUBMISSION")}))
        self.transport.add("PATCH", "/v1/appStoreVersions/ver-1", (200, {"data": app_store_version("ver-1", "1.0.0", "PREPARE_FOR_SUBMISSION")}))
        self.transport.add("GET", "/v1/apps/app-1/reviewSubmissions", (200, {"data": []}))
        self.transport.add("POST", "/v1/reviewSubmissions", (201, {"data": {"type": "reviewSubmissions", "id": "sub-1", "attributes": {"state": "READY_FOR_REVIEW"}}}))
        self.transport.add("GET", "/v1/reviewSubmissions/sub-1/items", (200, {"data": []}))
        self.transport.add("POST", "/v1/reviewSubmissionItems", (201, {"data": {"type": "reviewSubmissionItems", "id": "item-1"}}))
        self.transport.add("PATCH", "/v1/reviewSubmissions/sub-1", (200, {"data": {"type": "reviewSubmissions", "id": "sub-1", "attributes": {"state": "WAITING_FOR_REVIEW"}}}))

        self.assertEqual(self.run_submit(), 0)

        create_version = self.transport.calls_to("POST", "/v1/appStoreVersions")[0]["body"]
        self.assertEqual(create_version["data"]["attributes"], {"platform": "IOS", "versionString": "1.0.0"})
        self.assertEqual(create_version["data"]["relationships"]["app"]["data"]["id"], "app-1")

        attach = self.transport.calls_to("PATCH", "/v1/appStoreVersions/ver-1")[0]["body"]
        self.assertEqual(attach["data"]["relationships"]["build"]["data"], {"type": "builds", "id": "build-7"})

        item = self.transport.calls_to("POST", "/v1/reviewSubmissionItems")[0]["body"]["data"]["relationships"]
        self.assertEqual(item["reviewSubmission"]["data"]["id"], "sub-1")
        self.assertEqual(item["appStoreVersion"]["data"]["id"], "ver-1")

        submitted = self.transport.calls_to("PATCH", "/v1/reviewSubmissions/sub-1")[0]["body"]
        self.assertEqual(submitted["data"]["attributes"], {"submitted": True})
        self.assertIn("Submitted 1.0.0 (7) for App Store review", self.summary.text)

    def test_reuses_editable_version_and_open_submission(self) -> None:
        self.transport.add("GET", "/v1/apps/app-1/appStoreVersions", (200, {"data": [app_store_version("ver-9", "1.0.0", "DEVELOPER_REJECTED")]}))
        self.transport.add("PATCH", "/v1/appStoreVersions/ver-9", (200, {}))
        self.transport.add("GET", "/v1/apps/app-1/reviewSubmissions", (200, {"data": [{"type": "reviewSubmissions", "id": "sub-9", "attributes": {"state": "READY_FOR_REVIEW"}}]}))
        self.transport.add(
            "GET", "/v1/reviewSubmissions/sub-9/items",
            (200, {"data": [{"type": "reviewSubmissionItems", "id": "item-9",
                             "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": "ver-9"}}}}]}),
        )
        self.transport.add("PATCH", "/v1/reviewSubmissions/sub-9", (200, {}))

        self.assertEqual(self.run_submit(), 0)
        self.assertEqual(self.transport.calls_to("POST", "/v1/appStoreVersions"), [])
        self.assertEqual(self.transport.calls_to("POST", "/v1/reviewSubmissions"), [])
        self.assertEqual(self.transport.calls_to("POST", "/v1/reviewSubmissionItems"), [])
        self.assertEqual(len(self.transport.calls_to("PATCH", "/v1/reviewSubmissions/sub-9")), 1)

    def test_attach_only_when_submission_disabled(self) -> None:
        self.transport.add("GET", "/v1/apps/app-1/appStoreVersions", (200, {"data": [app_store_version("ver-1", "1.0.0", "PREPARE_FOR_SUBMISSION")]}))
        self.transport.add("PATCH", "/v1/appStoreVersions/ver-1", (200, {}))
        self.assertEqual(self.run_submit(submit=False), 0)
        self.assertEqual(self.transport.calls_to("GET", "/v1/apps/app-1/reviewSubmissions"), [])
        self.assertIn("Review submission was skipped", self.summary.text)

    def test_graceful_when_listing_metadata_incomplete(self) -> None:
        self.transport.add("GET", "/v1/apps/app-1/appStoreVersions", (200, {"data": [app_store_version("ver-1", "1.0.0", "PREPARE_FOR_SUBMISSION")]}))
        self.transport.add("PATCH", "/v1/appStoreVersions/ver-1", (200, {}))
        self.transport.add("GET", "/v1/apps/app-1/reviewSubmissions", (200, {"data": []}))
        self.transport.add("POST", "/v1/reviewSubmissions", (201, {"data": {"type": "reviewSubmissions", "id": "sub-1", "attributes": {}}}))
        self.transport.add("GET", "/v1/reviewSubmissions/sub-1/items", (200, {"data": []}))
        self.transport.add("POST", "/v1/reviewSubmissionItems", (201, {"data": {"type": "reviewSubmissionItems", "id": "item-1"}}))
        self.transport.add(
            "PATCH", "/v1/reviewSubmissions/sub-1",
            (409, {"errors": [{
                "status": "409",
                "code": "STATE_ERROR.ENTITY_STATE_INVALID",
                "title": "The request cannot be fulfilled because of the state of another resource.",
                "detail": "You must provide screenshots for the 6.9-inch iPhone display before submitting.",
                "associatedErrors": {"/v1/appStoreVersions/ver-1": [
                    {"code": "ENTITY_ERROR.ATTRIBUTE.REQUIRED", "title": "Missing attribute", "detail": "Age rating is required."}
                ]},
            }]}),
        )

        self.assertEqual(self.run_submit(), 0)
        self.assertIn("Manual step needed in App Store Connect", self.summary.text)
        self.assertIn("STATE_ERROR.ENTITY_STATE_INVALID", self.summary.text)
        self.assertIn("screenshots for the 6.9-inch iPhone display", self.summary.text)
        self.assertIn("Age rating is required.", self.summary.text)
        self.assertIn("Build **1.0.0 (7)** was uploaded successfully", self.summary.text)

    def test_graceful_when_app_record_missing(self) -> None:
        transport = FakeTransport()
        transport.add("GET", "/v1/apps", APPS_EMPTY)
        code = asc_release.cmd_submit(submit_args(), client=make_client(transport), summary=self.summary)
        self.assertEqual(code, 0)
        self.assertIn("No app record exists yet", self.summary.text)
        self.assertIn("New App", self.summary.text)

    def test_graceful_when_version_already_in_review(self) -> None:
        self.transport.add("GET", "/v1/apps/app-1/appStoreVersions", (200, {"data": [app_store_version("ver-1", "1.0.0", "WAITING_FOR_REVIEW")]}))
        self.assertEqual(self.run_submit(), 0)
        self.assertEqual(self.transport.calls_to("PATCH", "/v1/appStoreVersions/ver-1"), [])
        self.assertIn("already waiting for review", self.summary.text)

    def test_graceful_when_version_already_released(self) -> None:
        self.transport.add("GET", "/v1/apps/app-1/appStoreVersions", (200, {"data": [app_store_version("ver-1", "1.0.0", "READY_FOR_DISTRIBUTION")]}))
        self.assertEqual(self.run_submit(), 0)
        self.assertIn("Bump `MARKETING_VERSION`", self.summary.text)

    def test_graceful_when_build_processing_times_out(self) -> None:
        transport = FakeTransport()
        transport.add("GET", "/v1/apps", APPS_FOUND)
        transport.add("GET", "/v1/builds", (200, {"data": [build("7", "PROCESSING")]}))
        clock = FakeClock()
        code = asc_release.cmd_submit(submit_args(timeout_minutes=0.5), client=make_client(transport, clock), summary=self.summary)
        self.assertEqual(code, 0)
        self.assertEqual(clock.sleeps, [10, 10, 10])
        self.assertIn("Build is still processing", self.summary.text)

    def test_invalid_build_is_a_hard_failure(self) -> None:
        transport = FakeTransport()
        transport.add("GET", "/v1/apps", APPS_FOUND)
        transport.add("GET", "/v1/builds", (200, {"data": [build("7", "FAILED")]}))
        code = asc_release.cmd_submit(submit_args(), client=make_client(transport), summary=self.summary)
        self.assertEqual(code, 1)
        self.assertIn("Build processing failed", self.summary.text)

    def test_auth_error_is_a_hard_failure(self) -> None:
        transport = FakeTransport()
        transport.add("GET", "/v1/apps", (401, {"errors": [{"status": "401", "code": "NOT_AUTHORIZED", "title": "Authentication credentials are missing or invalid."}]}))
        code = asc_release.cmd_submit(submit_args(), client=make_client(transport), summary=self.summary)
        self.assertEqual(code, 1)
        self.assertIn("NOT_AUTHORIZED", self.summary.text)


class StepSummaryTests(QuietTestCase):
    def test_appends_markdown_to_github_step_summary_file(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = os.path.join(directory, "summary.md")
            summary = asc_release.StepSummary(path=path)
            summary.write("## one")
            summary.write("## two")
            self.assertEqual(Path(path).read_text(), "## one\n\n## two\n\n")


if __name__ == "__main__":
    unittest.main()
