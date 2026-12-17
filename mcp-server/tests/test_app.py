import importlib
import hashlib
import json
import os
import sys
import types
import unittest
import urllib.error
from datetime import date, timedelta
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import app


def setUpModule():
    if os.environ.get("MCP_REQUIRE_AWS_HANDLER") == "1":
        from awslabs.mcp_lambda_handler import MCPLambdaHandler

        if not isinstance(app.mcp, MCPLambdaHandler):
            raise AssertionError("Expected the AWS Labs MCP handler used by the Lambda")


class AppTest(unittest.TestCase):
    def setUp(self):
        os.environ.pop("SCHENGEN_API_BASE_URL", None)
        os.environ.pop("SCHENGEN_AGENT_AUTH_HEADER", None)
        os.environ.pop("SCHENGEN_AGENT_AUTH_PARAM", None)
        os.environ.pop("CLOUDFRONT_ORIGIN_AUTH_HEADER", None)
        os.environ.pop("CLOUDFRONT_ORIGIN_AUTH_PARAM", None)
        os.environ.pop("CLOUDFRONT_SIGNER_ROLE_ARN", None)
        os.environ.pop("SCHENGEN_MCP_MAX_REQUEST_BYTES", None)
        os.environ.pop("SCHENGEN_MCP_UPSTREAM_TIMEOUT_SECONDS", None)
        os.environ.pop("GA_ENABLED", None)
        os.environ.pop("GA_MEASUREMENT_ID", None)
        os.environ.pop("GA_API_SECRET", None)
        os.environ.pop("GA_API_SECRET_PARAM", None)
        self.app = importlib.reload(app)

    def test_outbound_requests_never_follow_redirects(self):
        handler = self.app.NoRedirect()
        for status in (301, 302, 303, 307, 308):
            self.assertIsNone(handler.redirect_request(None, None, status, "redirect", {}, "http://169.254.169.254/"))
        fake = mock.Mock()
        with mock.patch.object(self.app.urllib.request, "build_opener", return_value=fake) as build:
            request = urllib.request.Request("https://example.invalid")
            self.app.http_request(request, timeout=10)
            self.assertIsInstance(build.call_args.args[0], self.app.NoRedirect)
            fake.open.assert_called_once_with(request, timeout=10)

    def test_tools_list_exposes_create_calculation(self):
        response = self.app.lambda_handler(json_rpc_event("tools/list", {}), None)
        body = json.loads(response["body"])

        tools = body["result"]["tools"]
        tools_by_name = {tool["name"]: tool for tool in tools}
        tool = tools_by_name["create_schengen_calculation"]
        schema = tool["inputSchema"]

        self.assertIn("website link", tool["description"])
        self.assertIn("show the returned website link to the user", tool["description"])
        self.assertIn("list_supported_countries", tools_by_name)
        self.assertIn("list_supported_passports", tools_by_name)
        user = schema["properties"]["user"]
        self.assertEqual(["passport"], user["required"])
        tracking = user["properties"]["visa_tracking_enabled"]
        self.assertEqual("boolean", tracking["type"])
        self.assertIs(False, tracking["default"])
        self.assertNotIn("nationality", user["properties"])
        self.assertFalse(user["additionalProperties"])
        self.assertRegex("GB-BOTC", schema["properties"]["user"]["properties"]["passport"]["pattern"])
        self.assertEqual(["user", "trips"], schema["required"])
        self.assertEqual("array", schema["properties"]["visas"]["type"])
        self.assertNotIn("visas", schema["required"])
        visa = schema["properties"]["visas"]["items"]
        self.assertIn("no_entries", visa["required"])
        limit = visa["properties"]["no_entries"]
        self.assertEqual((0, 2147483647), (limit["minimum"], limit["maximum"]))
        self.assertIn("0 only for confirmed unlimited entries", limit["description"])
        self.assertIn("omit this visa", limit["description"])
        for phrase in ("several passports", "Guam", "France", "scan", "Never default to US"):
            self.assertIn(phrase, tool["description"])
            self.assertIn(phrase, tools_by_name["list_supported_passports"]["description"])
        self.assertIn("US, GB, AU", schema["properties"]["user"]["properties"]["passport"]["description"])
        self.assertIn("FR, DE", schema["properties"]["trips"]["items"]["properties"]["country_code"]["description"])
        self.assertIn("Entry and exit", schema["properties"]["trips"]["description"])
        self.assertIn("do not pass country names", schema["properties"]["trips"]["description"])
        self.assertEqual("^[A-Z]{2}$", schema["properties"]["trips"]["items"]["properties"]["country_code"]["pattern"])

    def test_calculation_upstream_rejects_unapproved_origins_before_credentials_or_network(self):
        for origin in (
            "http://schengen-calculator.com", "http://127.0.0.1", "https://127.0.0.1",
            "http://169.254.169.254", "https://[::1]", "https://localhost", "https://example.test",
            "https://schengen-calculator.com.example.test", "https://user@schengen-calculator.com",
            "https://schengen-calculator.com:8443", "https://schengen-calculator.com/other",
            "https://schengen-calculator.com?target=private", "https://schengen-calculator.com#private",
            "https://schengen-calculator.com\n", "",
        ):
            with self.subTest(origin=origin):
                os.environ["SCHENGEN_API_BASE_URL"] = origin
                with mock.patch.object(self.app, "http_request") as send, \
                     mock.patch.object(self.app, "agent_auth_secret") as credential:
                    result = self.app.post_calculation({})
                self.assertEqual("error", result["status"])
                self.assertEqual("ConfigurationError", result["error"]["type"])
                send.assert_not_called()
                credential.assert_not_called()

    def test_calculation_upstream_accepts_only_deployed_origins_and_default(self):
        production = "https://schengen-calculator.com"
        staging = "https://test.schengen-calculator.com"
        for configured, expected in ((None, production), (production, production), (staging, staging),
                                     (staging + "/", staging)):
            with self.subTest(configured=configured):
                if configured is None:
                    os.environ.pop("SCHENGEN_API_BASE_URL", None)
                else:
                    os.environ["SCHENGEN_API_BASE_URL"] = configured
                reply = mock.MagicMock()
                reply.__enter__.return_value.read.return_value = b'{"status":"safe"}'
                with mock.patch.object(self.app, "http_request", return_value=reply) as send:
                    self.assertEqual({"status": "safe"}, self.app.post_calculation({}))
                self.assertEqual(expected + "/api/v1/calculations", send.call_args.args[0].full_url)

    def test_tools_list_tracks_ga_event_when_configured(self):
        os.environ["GA_ENABLED"] = "true"
        os.environ["GA_MEASUREMENT_ID"] = "G-TEST"
        os.environ["GA_API_SECRET"] = "secret"
        ga_payloads = []

        class FakeGaResponse:
            def close(self):
                return None

        def fake_urlopen(request, timeout):
            ga_payloads.append(json.loads(request.data.decode("utf-8")))
            return FakeGaResponse()

        event = json_rpc_event(
            "tools/list",
            {},
            headers={"User-Agent": "ExampleAgent/1.0", "X-Forwarded-For": "203.0.113.7"},
            source_ip="198.51.100.9",
        )
        with mock.patch.object(self.app, "http_request", fake_urlopen):
            response = self.app.lambda_handler(event, None)
            self.app.lambda_handler(event, None)

        self.assertEqual(200, response["statusCode"])
        event = ga_payloads[0]["events"][0]
        self.assertEqual("mcp_tools_list_called", event["name"])
        self.assertEqual(3, event["params"]["tool_count"])
        self.assertEqual(200, event["params"]["status_code"])
        self.assertEqual("mcp", event["params"]["source"])
        self.assertEqual(ga_payloads[0]["client_id"], ga_payloads[1]["client_id"])

    def test_list_supported_countries_tool_returns_lookup_data(self):
        result = self.app.list_supported_countries()
        body = json.loads(result)
        countries = body["countries"]

        us = next(country for country in countries if country["code"] == "US")
        france = next(country for country in countries if country["code"] == "FR")

        self.assertEqual("United States", us["name"])
        self.assertNotIn("nationality", us)
        passports = json.loads(self.app.list_supported_passports())["passports"]
        codes = {entry["code"] for entry in passports}
        self.assertIn("GB-BOTC", codes)
        self.assertNotIn("GU", codes)
        self.assertNotIn("GB-BOTC", {entry["code"] for entry in countries})
        self.assertIn("GU", {entry["code"] for entry in countries})
        self.assertEqual(passports, json.loads(self.app.supported_passports_resource())["passports"])
        self.assertFalse(us["schengen"])
        self.assertEqual("France", france["name"])
        self.assertTrue(france["schengen"])

    def test_list_supported_countries_tracks_ga_event_when_configured(self):
        os.environ["GA_ENABLED"] = "true"
        os.environ["GA_MEASUREMENT_ID"] = "G-TEST"
        os.environ["GA_API_SECRET"] = "secret"
        ga_payloads = []

        class FakeGaResponse:
            def close(self):
                return None

        def fake_urlopen(request, timeout):
            ga_payloads.append(json.loads(request.data.decode("utf-8")))
            return FakeGaResponse()

        with mock.patch.object(self.app, "http_request", fake_urlopen):
            result = self.app.list_supported_countries()

        countries = json.loads(result)["countries"]
        event = ga_payloads[0]["events"][0]
        self.assertEqual("mcp_list_supported_countries_called", event["name"])
        self.assertEqual(len(countries), event["params"]["country_count"])
        self.assertGreater(event["params"]["schengen_country_count"], 0)
        self.assertEqual("mcp", event["params"]["source"])

    def test_supported_countries_resource_returns_lookup_data(self):
        response = self.app.lambda_handler(
            json_rpc_event("resources/read", {"uri": "schengen://supported-countries"}),
            None,
        )

        content = json.loads(response["body"])["result"]["contents"][0]
        body = json.loads(content["text"])

        self.assertEqual("application/json", content["mimeType"])
        self.assertTrue(any(country["code"] == "DE" and country["schengen"] for country in body["countries"]))

    def test_supported_passports_resource_uses_passport_catalog(self):
        response = self.app.lambda_handler(
            json_rpc_event("resources/read", {"uri": "schengen://supported-passports"}), None
        )
        content = json.loads(response["body"])["result"]["contents"][0]
        self.assertEqual(json.loads(self.app.list_supported_passports()), json.loads(content["text"]))

    def test_supported_countries_payload_is_memoized(self):
        with mock.patch.object(self.app.ET, "parse", wraps=self.app.ET.parse) as parse:
            self.app.supported_countries_payload()
            self.app.supported_countries_payload()

        self.assertEqual(1, parse.call_count)

    def test_create_schengen_calculation_posts_to_rails_api(self):
        os.environ["SCHENGEN_API_BASE_URL"] = "https://test.schengen-calculator.com"
        os.environ["SCHENGEN_AGENT_AUTH_HEADER"] = "agent-secret"
        captured = {}

        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, _type, _value, _traceback):
                return None

            def read(self):
                return json.dumps({
                    "status": "safe",
                    "reference_date": "2026-01-10",
                    "days_used": 10,
                    "days_remaining": 80,
                    "next_entry_date": "2026-01-11",
                    "summary": "The recorded trips use 10 Schengen days, with 80 days remaining.",
                    "web_url": "https://example.test/en/days",
                    "trips": [
                        {
                            "country_code": "FR",
                            "country_name": "France",
                            "entry_date": "2026-01-01",
                            "exit_date": "2026-01-10",
                            "days": 10,
                        }
                    ],
                }).encode("utf-8")

        def fake_urlopen(request, timeout):
            captured["url"] = request.full_url
            captured["timeout"] = timeout
            captured["body"] = json.loads(request.data.decode("utf-8"))
            captured["headers"] = {key.lower(): value for key, value in request.header_items()}
            return FakeResponse()

        with mock.patch.object(self.app, "http_request", fake_urlopen):
            result = self.app.create_schengen_calculation(
                user={"first_name": "Sam", "passport": "GB-BOTC", "visa_tracking_enabled": True},
                trips=[{"country_code": "FR", "entry_date": "2026-01-01", "exit_date": "2026-01-10"}],
            )

        self.assertTrue(result.startswith("Totals as of 2026-01-10 (end of the last recorded trip).\n"))
        self.assertIn("The recorded trips use 10 Schengen days, with 80 days remaining.", result)
        self.assertIn("Next entry after the last recorded Schengen stay (90/180-day rule): 2026-01-11.", result)
        self.assertIn("Show this website link to the user", result)
        self.assertIn("https://example.test/en/days", result)
        self.assertIn("France: 2026-01-01 to 2026-01-10, 10 days", result)
        self.assertIn('"web_url": "https://example.test/en/days"', result)
        self.assertEqual("https://test.schengen-calculator.com/api/v1/calculations", captured["url"])
        self.assertEqual(10, captured["timeout"])
        self.assertEqual("GB-BOTC", captured["body"]["user"]["passport"])
        self.assertIs(True, captured["body"]["user"]["visa_tracking_enabled"])
        self.assertEqual([], captured["body"]["visas"])
        self.assertEqual("mcp", captured["headers"]["x-schengen-agent-source"])
        self.assertEqual("agent-secret", captured["headers"]["x-schengen-agent-auth"])
        self.assertTrue(captured["headers"]["x-schengen-agent-client-id"])

    def test_required_visa_guidance_is_relayed_without_tracking_or_visa_records(self):
        message = "A short-stay Schengen visa is generally required for this passport."
        result = {
            "person": {"passport": "IN", "visa_tracking_enabled": False},
            "passport_guidance": {
                "requirement": "visa_required", "message": message, "conditions": [],
                "verify": "Verify requirements.", "official_url": "https://example.org/policy",
                "guide_url": "https://example.org/guide",
            },
        }
        with mock.patch.object(self.app, "post_calculation", return_value=result) as post:
            answer = self.app.create_schengen_calculation(
                user={"passport": "IN", "visa_tracking_enabled": False},
                trips=[{"country_code": "FR", "entry_date": "2026-01-01", "exit_date": "2026-01-10"}],
            )
        payload = post.call_args.args[0]
        self.assertIs(False, payload["user"]["visa_tracking_enabled"])
        self.assertEqual([], payload["visas"])
        self.assertIn(message, answer.split("Raw calculation data:")[0])

    def test_guidance_keeps_ordered_sources_and_handles_inapplicable_limits(self):
        guidance = {
            "message": "Conditions apply",
            "conditions": [
                {"text": "First note.", "url": "https://example.org/first"},
                {"text": "Second note.", "url": "https://example.org/second"},
            ],
            "verify": "Verify requirements.",
            "official_url": "https://example.org/policy",
            "guide_url": "https://example.org/guide",
        }
        def formatted(status):
            body = self.app.format_tool_response({"status": status, "passport_guidance": guidance})
            return body.split("Raw calculation data:")[0]

        message = formatted("safe")
        self.assertIn("Conditions apply", message)
        self.assertIn("First note. https://example.org/first\n- Second note. https://example.org/second", message)
        guidance["conditions"] = []
        self.assertIn("Verify requirements.\nhttps://example.org/policy", formatted("safe"))
        guidance["message"] = "The standard limit does not apply."
        message = formatted("not_applicable")
        self.assertIn(guidance["message"], message)
        self.assertNotIn("Days remaining", message)
        self.assertNotIn("Next entry", message)

    def test_day_counts_do_not_imply_visa_eligibility_without_a_next_entry_date(self):
        message = self.app.format_tool_response({"status": "safe", "days_used": 0})
        self.assertIn("Check visa and other entry requirements separately.", message)

    def test_tool_keeps_trip_history_separate_from_departure_balance(self):
        def day(offset):
            return (date(2026, 1, 1) + timedelta(days=offset)).isoformat()

        for segments, total, peak, used in [
            ([(0, 89)], 0, 0, 90), ([(0, 90)], 1, 1, 91), ([(0, 213)], 124, 90, 180),
            ([(0, 90), (90, 92)], 3, 3, 93), ([(0, 90), (271, 361)], 2, 1, 91),
            ([(0, 90), (271, 272)], 1, 1, 2),
        ]:
            with self.subTest(segments=segments):
                trips = [
                    {"country_code": code, "entry_date": day(start), "exit_date": day(end)}
                    for code, (start, end) in zip(["FR", "DE"], segments)
                ]
                result = {
                    "status": "overstay" if total else "warning",
                    "reference_date": trips[-1]["exit_date"],
                    "overstay_days": total, "peak_window_excess_days": peak,
                    "days_used": used, "days_remaining": max(90 - used, 0),
                }
                with mock.patch.object(self.app, "post_calculation", return_value=result):
                    response = self.app.lambda_handler(json_rpc_event("tools/call", {
                        "name": "create_schengen_calculation",
                        "arguments": {"user": {"passport": "US"}, "trips": trips},
                    }), None)
                text = json.loads(response["body"])["result"]["content"][0]["text"]
                visible, raw = text.split("Raw calculation data:\n")
                self.assertEqual(result, json.loads(raw))
                self.assertIn(f"Total overstay days across all trips: {total}.", visible)
                self.assertIn(f"Peak excess in a single 180-day window: {peak} day", visible)
                self.assertIn(f"Days used: {used}. Days remaining: {max(90 - used, 0)}.", visible)
                self.assertIn("Check visa and other entry requirements separately.", visible)

    def test_mcp_shows_the_reentry_caution_directly_after_the_date(self):
        caution = "Overstay in the year before entry. Check with the authorities before re-entering."
        result = self.app.format_tool_response({
            "status": "overstay",
            "overstay_days": 1,
            "next_entry_date": "2026-07-01",
            "reentry_caution": caution,
        })

        main_text = result.split("\n\nRaw calculation data:", 1)[0]
        self.assertIn(f"Next entry after the last recorded Schengen stay (90/180-day rule): 2026-07-01.\n{caution}", main_text)

    def test_mcp_keeps_the_gibraltar_scope_notice_and_official_link_visible(self):
        message = "Gibraltar residence or other exemptions are not checked."
        url = "https://www.gov.uk/foreign-travel-advice/gibraltar/entry-requirements#visa-requirements"
        result = self.app.format_tool_response({
            "status": "overstay",
            "days_used": 91,
            "days_remaining": 0,
            "gibraltar_guidance": {"message": message, "official_url": url},
        })
        visible = result.split("\n\nRaw calculation data:", 1)[0]
        self.assertIn(f"{message}\n{url}", visible)

    def test_create_schengen_calculation_reads_agent_auth_from_ssm_parameter(self):
        os.environ["SCHENGEN_API_BASE_URL"] = "https://test.schengen-calculator.com"
        os.environ["SCHENGEN_AGENT_AUTH_PARAM"] = "/scheng/test/schengen_agent_auth_header"
        captured = {}

        class FakeSsmClient:
            def get_parameter(self, Name, WithDecryption):
                self.request = {"Name": Name, "WithDecryption": WithDecryption}
                return {"Parameter": {"Value": "agent-secret-from-ssm"}}

        fake_client = FakeSsmClient()
        fake_boto3 = types.SimpleNamespace(client=lambda service: fake_client)

        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, _type, _value, _traceback):
                return None

            def read(self):
                return json.dumps({
                    "status": "safe",
                    "summary": "Created.",
                    "web_url": "https://example.test/en/days",
                    "trips": [],
                }).encode("utf-8")

        def fake_urlopen(request, timeout):
            captured["headers"] = {key.lower(): value for key, value in request.header_items()}
            return FakeResponse()

        with mock.patch.dict(sys.modules, {"boto3": fake_boto3}):
            with mock.patch.object(self.app, "http_request", fake_urlopen):
                self.app.create_schengen_calculation(
                    user={"first_name": "Sam", "passport": "US"},
                    trips=[{"country_code": "FR", "entry_date": "2026-01-01", "exit_date": "2026-01-10"}],
                )

        self.assertEqual(
            {"Name": "/scheng/test/schengen_agent_auth_header", "WithDecryption": True},
            fake_client.request,
        )
        self.assertEqual("agent-secret-from-ssm", captured["headers"]["x-schengen-agent-auth"])

    def test_tool_call_forwards_original_mcp_client_id_to_rails(self):
        os.environ["SCHENGEN_API_BASE_URL"] = "https://test.schengen-calculator.com"
        os.environ["SCHENGEN_AGENT_AUTH_HEADER"] = "agent-secret"
        captured = {}

        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, _type, _value, _traceback):
                return None

            def read(self):
                return json.dumps({
                    "status": "safe",
                    "summary": "Created.",
                    "web_url": "https://example.test/en/days",
                    "trips": [],
                }).encode("utf-8")

        def fake_urlopen(request, timeout):
            captured["headers"] = {key.lower(): value for key, value in request.header_items()}
            return FakeResponse()

        event = json_rpc_event(
            "tools/call",
            {
                "name": "create_schengen_calculation",
                "arguments": {
                    "user": {"passport": "US"},
                    "trips": [{"country_code": "FR", "entry_date": "2026-01-01", "exit_date": "2026-01-10"}],
                },
            },
            headers={"User-Agent": "ExampleAgent/1.0", "X-Forwarded-For": "203.0.113.7"},
            source_ip="198.51.100.9",
        )

        with mock.patch.object(self.app, "http_request", fake_urlopen):
            response = self.app.lambda_handler(event, None)

        self.assertEqual(200, response["statusCode"])
        self.assertEqual("mcp", captured["headers"]["x-schengen-agent-source"])
        self.assertEqual("agent-secret", captured["headers"]["x-schengen-agent-auth"])
        self.assertEqual(self.app.client_id_for_event(event), captured["headers"]["x-schengen-agent-client-id"])

    def test_client_id_ignores_spoofable_headers_without_cloudfront_auth(self):
        event_one = json_rpc_event(
            "tools/list",
            {},
            headers={
                "User-Agent": "ExampleAgent/1.0",
                "X-Forwarded-For": "203.0.113.7",
                "X-Schengen-Client-Ip": "198.51.100.10",
            },
            source_ip="198.51.100.9",
        )
        event_two = json_rpc_event(
            "tools/list",
            {},
            headers={
                "User-Agent": "DifferentAgent/2.0",
                "X-Forwarded-For": "203.0.113.99",
                "X-Schengen-Client-Ip": "198.51.100.200",
            },
            source_ip="198.51.100.9",
        )

        self.assertEqual(self.app.client_id_for_event(event_one), self.app.client_id_for_event(event_two))

    def test_viewer_identity_requires_exact_verified_signer_role_not_bearer(self):
        os.environ["CLOUDFRONT_SIGNER_ROLE_ARN"] = "arn:aws:iam::123456789012:role/OriginSigner"
        event = json_rpc_event("tools/list", {}, headers={
            "X-Schengen-Origin-Auth": "old-secret", "X-Schengen-Client-Ip": "203.0.113.7"
        }, source_ip="198.51.100.9")
        untrusted_id = self.app.client_id_for_event(event)
        with mock.patch.object(self.app.mcp, "handle_request") as handle:
            self.assertEqual(403, self.app.lambda_handler(event, None)["statusCode"])
            handle.assert_not_called()
        for arn in ["arn:aws:sts::123456789012:assumed-role/OtherRole/session",
                    "arn:aws:sts::999999999999:assumed-role/OriginSigner/session",
                    "arn:aws:sts::123456789012:assumed-role/OriginSignerExtra/session"]:
            event["requestContext"]["authorizer"] = {"iam": {"userArn": arn}}
            self.assertEqual(untrusted_id, self.app.client_id_for_event(event))
            self.assertEqual(403, self.app.lambda_handler(event, None)["statusCode"])
        event["requestContext"]["authorizer"] = {"iam": {
            "userArn": "arn:aws:sts::123456789012:assumed-role/OriginSigner/session"}}
        self.assertEqual(hashlib.sha256(b"cloudfront:203.0.113.7").hexdigest()[:32],
                         self.app.client_id_for_event(event))
        self.assertEqual(200, self.app.lambda_handler(event, None)["statusCode"])
        event["headers"]["X-Schengen-Client-Ip"] = "bad,203.0.113.7"
        self.assertEqual(untrusted_id, self.app.client_id_for_event(event))

    def test_lambda_handler_rejects_large_mcp_request_before_parsing(self):
        os.environ["SCHENGEN_MCP_MAX_REQUEST_BYTES"] = "10"

        response = self.app.lambda_handler({
            "headers": {},
            "requestContext": {"http": {"method": "POST", "sourceIp": "203.0.113.9"}},
            "body": "{" + ("x" * 20),
        }, None)

        body = json.loads(response["body"])
        self.assertEqual(413, response["statusCode"])
        self.assertEqual("payload_too_large", body["error"]["code"])
        self.assertEqual(10, body["error"]["limit"])
        self.assertGreater(body["error"]["received"], 10)

    def test_create_schengen_calculation_returns_clear_upstream_error(self):
        def fake_urlopen(_request, timeout):
            raise urllib.error.HTTPError(
                url="https://example.test/api/v1/calculations",
                code=413,
                msg="Payload Too Large",
                hdrs={},
                fp=Body(b'{"error":{"code":"too_many_trips","limit":50}}'),
            )

        with mock.patch.object(self.app, "http_request", fake_urlopen):
            result = self.app.create_schengen_calculation(
                user={"first_name": "Sam", "passport": "US"},
                trips=[{"country_code": "FR", "entry_date": "2026-01-01", "exit_date": "2026-01-10"}],
            )

        self.assertIn("The Schengen calculation could not be created.", result)
        self.assertIn("API status: 413.", result)
        self.assertIn("too_many_trips", result)

    def test_create_schengen_calculation_tracks_ga_event_when_configured(self):
        os.environ["SCHENGEN_API_BASE_URL"] = "https://test.schengen-calculator.com"
        os.environ["GA_ENABLED"] = "true"
        os.environ["GA_MEASUREMENT_ID"] = "G-TEST"
        os.environ["GA_API_SECRET"] = "secret"
        ga_payloads = []

        class FakeApiResponse:
            def __enter__(self):
                return self

            def __exit__(self, _type, _value, _traceback):
                return None

            def read(self):
                return json.dumps({
                    "status": "safe",
                    "summary": "Created.",
                    "web_url": "https://example.test/en/days",
                    "trips": [],
                }).encode("utf-8")

        class FakeGaResponse:
            def close(self):
                return None

        def fake_urlopen(request, timeout):
            if "google-analytics.com" in request.full_url:
                ga_payloads.append(json.loads(request.data.decode("utf-8")))
                return FakeGaResponse()
            return FakeApiResponse()

        with mock.patch.object(self.app, "http_request", fake_urlopen):
            self.app.create_schengen_calculation(
                user={"first_name": "Sam", "passport": "US"},
                trips=[{"country_code": "FR", "entry_date": "2026-01-01", "exit_date": "2026-01-10"}],
            )

        event = ga_payloads[0]["events"][0]
        self.assertEqual("mcp_create_schengen_calculation_called", event["name"])
        self.assertEqual("safe", event["params"]["upstream_status"])
        self.assertEqual(1, event["params"]["trip_count"])
        self.assertEqual("mcp", event["params"]["source"])

    def test_staging_skips_analytics_even_with_credentials(self):
        os.environ["GA_MEASUREMENT_ID"] = "G-TEST"
        os.environ["GA_API_SECRET"] = "secret"
        with mock.patch.object(self.app, "ga_api_secret") as secret:
            self.app.track_ga_event("test", {})
            secret.assert_not_called()

    def test_ga_api_secret_reads_configured_ssm_parameter(self):
        os.environ["GA_API_SECRET_PARAM"] = "/scheng/test/ga_api_secret"

        class FakeSsmClient:
            def get_parameter(self, Name, WithDecryption):
                self.request = {"Name": Name, "WithDecryption": WithDecryption}
                return {"Parameter": {"Value": "ssm-secret"}}

        fake_client = FakeSsmClient()
        fake_boto3 = types.SimpleNamespace(client=lambda service_name: fake_client)

        with mock.patch.dict(sys.modules, {"boto3": fake_boto3}):
            self.assertEqual("ssm-secret", self.app.ga_api_secret())

        self.assertEqual({"Name": "/scheng/test/ga_api_secret", "WithDecryption": True}, fake_client.request)

    def test_tools_call_returns_assistant_ready_text_without_json_string_escaping(self):
        os.environ["SCHENGEN_API_BASE_URL"] = "https://test.schengen-calculator.com"

        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, _type, _value, _traceback):
                return None

            def read(self):
                return json.dumps({
                    "status": "warning",
                    "reference_date": "2026-03-31",
                    "days_used": 90,
                    "days_remaining": 0,
                    "summary": "The recorded trips use all 90 Schengen days.",
                    "web_url": "https://example.test/en/days",
                    "trips": [],
                }).encode("utf-8")

        with mock.patch.object(self.app, "http_request", lambda _request, timeout: FakeResponse()):
            response = self.app.lambda_handler(
                json_rpc_event(
                    "tools/call",
                    {
                        "name": "create_schengen_calculation",
                        "arguments": {
                            "user": {"passport": "US"},
                            "trips": [{"country_code": "FR", "entry_date": "2026-01-01", "exit_date": "2026-03-31"}],
                        },
                    },
                ),
                None,
            )

        text = json.loads(response["body"])["result"]["content"][0]["text"]
        self.assertIn("Totals as of 2026-03-31 (end of the last recorded trip).", text)
        self.assertIn("The recorded trips use all 90 Schengen days.", text)
        self.assertIn("Show this website link to the user", text)
        self.assertIn("https://example.test/en/days", text)
        self.assertNotIn("\\n", text)


def json_rpc_event(method, params, headers=None, source_ip="203.0.113.9"):
    return {
        "headers": {"Content-Type": "application/json", **(headers or {"User-Agent": "MCP test agent"})},
        "requestContext": {"http": {"method": "POST", "sourceIp": source_ip}},
        "body": json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}),
    }


class Body:
    def __init__(self, value):
        self.value = value

    def read(self):
        return self.value

    def close(self):
        return None


if __name__ == "__main__":
    unittest.main()
