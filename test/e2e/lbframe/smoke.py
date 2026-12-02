"""Exercise an isolated Plausible CE instance with synthetic data."""

import http.cookiejar
import json
import os
import re
import subprocess
import time
from html import unescape
from html.parser import HTMLParser
from urllib.parse import quote, urlencode, urlsplit
from urllib.request import HTTPCookieProcessor, Request, build_opener

BASE = os.environ["BASE_URL"]
PASSWORD = os.environ["LBFRAME_SMOKE_PASSWORD"]
SCENARIO = os.environ["LBFRAME_SMOKE_SCENARIO"]
SITE = f"smoke-{SCENARIO}.example"


class Inputs(HTMLParser):
    def __init__(self, html):
        super().__init__()
        self.values = {}
        self.feed(html)

    def handle_starttag(self, tag, attrs):
        if tag == "input":
            attr = dict(attrs)
            if attr.get("name") and "value" in attr:
                self.values[attr["name"]] = attr["value"]


def browser_request(browser, path, form=None):
    data = urlencode(form, doseq=True).encode() if form is not None else None
    headers = {"Origin": BASE} if form is not None else {}
    with browser.open(Request(BASE + path, data=data, headers=headers), timeout=10) as response:
        return response.read().decode()


def post_form(browser, path, csrf, form):
    return browser_request(browser, path, {"_csrf_token": csrf, **form})


def api(key, method, path, payload=None):
    args = [
        "curl", "--silent", "--show-error", "--fail-with-body", "--max-time", "10",
        "-X", method, "--header", "@-", "--header", "Content-Type: application/json",
    ]
    if payload is not None:
        args += ["--data-binary", json.dumps(payload)]
    response = subprocess.run(
        args + [BASE + "/api/v1/sites" + path],
        input=f"Authorization: Bearer {key}\n",
        capture_output=True, text=True, check=True,
    )
    return json.loads(response.stdout)


def event(name, visitor):
    user_agent = (
        "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) "
        f"Chrome/{120 + visitor}.0.0.0 Safari/537.36"
    )
    args = [
        "curl", "--silent", "--show-error", "--fail", "--max-time", "10",
        "--dump-header", "-", "-o", "/dev/null", "--user-agent", user_agent,
        "--header", "Content-Type: application/json",
        "--data-binary", json.dumps({"name": name, "domain": SITE, "url": f"https://{SITE}/"}),
        BASE + "/api/event",
    ]
    for _ in range(60):
        response = subprocess.run(args, capture_output=True, text=True, check=True)
        if "x-plausible-dropped" not in response.stdout.lower():
            return
        time.sleep(1)
    raise AssertionError(f"Event rejected: {name}")


def main():
    browser = build_opener(HTTPCookieProcessor(http.cookiejar.CookieJar()))
    login = Inputs(browser_request(browser, "/login"))
    post_form(browser, "/login", login.values["_csrf_token"], {
        "user[email]": "smoke-owner@example.test", "user[password]": PASSWORD,
    })

    key_form = Inputs(browser_request(browser, "/settings/api-keys/new"))
    key = key_form.values["api_key[key]"]
    post_form(browser, "/settings/api-keys", key_form.values["_csrf_token"], {
        "api_key[name]": "Smoke provisioning",
        "api_key[type]": "sites_api",
        "api_key[key]": key,
    })

    site = api(key, "POST", "", {"domain": SITE})
    assert site["domain"] == SITE and site["timezone"] == "Etc/UTC"
    assert api(key, "GET", f"/{SITE}")["domain"] == SITE

    ids = [
        api(key, "PUT", "/goals", {"site_id": SITE, "goal_type": "event", "event_name": goal})["id"]
        for goal in ("Signup", "Purchase")
    ]

    path = f"/{SITE}/settings/funnels"
    form = Inputs(browser_request(browser, path))
    assert "Smoke checkout" in post_form(browser, path, form.values["_csrf_token"], {
        "funnel[name]": "Smoke checkout", "funnel[goal_ids][]": ids,
    })

    # Two starters, one converter. A purchase from a third visitor is outside the funnel.
    event("pageview", 1)
    event("pageview", 2)
    event("Signup", 1)
    event("Signup", 2)
    event("Purchase", 3)
    time.sleep(1.1)
    event("Purchase", 1)

    # The dashboard appears once the first pageview reaches ClickHouse.
    for _ in range(25):
        dashboard = browser_request(browser, f"/{SITE}?period=day")
        match = re.search(r'data-funnels="([^"]+)"', dashboard)
        if match:
            break
        time.sleep(1)
    else:
        raise AssertionError("Dashboard does not expose funnel definitions")
    funnel = next(f for f in json.loads(unescape(match[1])) if f["name"] == "Smoke checkout")
    expected_source = "https://github.com/lbframe/plausible-ce"
    if build_ref := os.environ.get("LBFRAME_SMOKE_BUILD_REF"):
        expected_source += f"/tree/{quote(build_ref, safe='')}"
    assert f'href="{expected_source}"' in dashboard

    shared_link = api(key, "PUT", "/shared-links", {"site_id": SITE, "name": "Smoke embed"})
    shared_url = urlsplit(shared_link["url"])
    embedded = browser_request(browser, f"{shared_url.path}?{shared_url.query}&embed=true")
    assert f'href="{expected_source}"' in embedded
    print(f"{SCENARIO}: dashboard and embedded source link: {expected_source}")

    for _ in range(25):
        report = json.loads(browser_request(
            browser, f"/api/stats/{SITE}/lbframe-funnels/{funnel['id']}?period=day",
        ))
        if [step["visitors"] for step in report["steps"]] == [2, 1]:
            break
        time.sleep(1)
    else:
        raise AssertionError(f"Unexpected funnel report: {report}")

    second = report["steps"][1]
    assert second["conversion_from_start"] == second["conversion_from_previous"] == 50.0
    assert second["drop_off"] == 1 and second["drop_off_percentage"] == 50.0
    assert api(key, "DELETE", f"/{SITE}") == {"deleted": "true"}
    print(f"{SCENARIO}: UI key and funnel, Sites API, event ingestion, report 2 → 1 (50%), site deletion")


if __name__ == "__main__":
    main()
