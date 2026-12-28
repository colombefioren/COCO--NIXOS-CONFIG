"""Show a desktop popup shortly before each Google Calendar event.

Reads the calendar's secret iCal address(es), one per line, from URL_FILE.
Meant to run once a minute from a systemd user timer.
"""

import datetime as dt
import hashlib
import html
import json
import os
import pathlib
import subprocess
import sys
import time
import urllib.request

import icalendar
import recurring_ical_events

URL_FILE = pathlib.Path(os.environ.get("GCAL_URL_FILE", "/etc/nixos/secrets/gcal-ics.url"))
CACHE = pathlib.Path(os.environ.get("XDG_CACHE_HOME", pathlib.Path.home() / ".cache")) / "gcal-notify"
LEAD = dt.timedelta(minutes=int(os.environ.get("GCAL_LEAD_MINUTES", "10")))
# Still announce an event that began while the machine was asleep or offline.
GRACE = dt.timedelta(minutes=5)
REFRESH_SECONDS = 5 * 60
# All-day events (birthdays, holidays) are announced from this hour, not at midnight.
ALL_DAY_HOUR = 9


def load_calendar(url):
    """Return the parsed feed, falling back to the last good copy when offline."""
    cached = CACHE / (hashlib.sha256(url.encode()).hexdigest() + ".ics")
    if not cached.exists() or time.time() - cached.stat().st_mtime > REFRESH_SECONDS:
        try:
            with urllib.request.urlopen(url, timeout=30) as response:
                data = response.read()
            icalendar.Calendar.from_ical(data)
            cached.write_bytes(data)
        except (OSError, ValueError) as error:
            # The address is a secret, so only the error type reaches the journal.
            print(f"calendar refresh failed: {type(error).__name__}", file=sys.stderr)
    if not cached.exists():
        return None
    return icalendar.Calendar.from_ical(cached.read_bytes())


def due_events(calendar, now):
    """Yield (key, title, body) for every event that should be announced now."""
    for event in recurring_ical_events.of(calendar).between(now - GRACE, now + LEAD):
        if str(event.get("STATUS", "")).upper() == "CANCELLED":
            continue
        start = event["DTSTART"].dt
        if isinstance(start, dt.datetime):
            start = start.astimezone()
            if not now - GRACE <= start <= now + LEAD:
                continue
            when = f"at {start:%H:%M}"
        else:
            if start != now.date() or now.hour < ALL_DAY_HOUR:
                continue
            when = "all day today"
        # Anyone can send an invite, and the popup renders markup.
        # notify-send decodes backslash sequences in the body, so double them too.
        location = html.escape(str(event.get("LOCATION", "")), quote=False).replace("\\", "\\\\")
        body = f"{when}\n{location}" if location else when
        key = f"{event.get('UID', '')}|{start.isoformat()}"
        # The title switches to rich text if it looks like a tag, so drop "<".
        title = str(event.get("SUMMARY", "(no title)")).replace("<", "\u2039")
        yield key, title, body


def main():
    if not URL_FILE.exists():
        return
    CACHE.mkdir(mode=0o700, parents=True, exist_ok=True)
    state_file = CACHE / "notified.json"
    notified = json.loads(state_file.read_text()) if state_file.exists() else {}
    now = dt.datetime.now().astimezone()

    for url in URL_FILE.read_text().split():
        calendar = load_calendar(url)
        if calendar is None:
            continue
        for key, title, body in due_events(calendar, now):
            if key in notified:
                continue
            subprocess.run(
                ["notify-send", "--app-name=Google Calendar", "--icon=x-office-calendar",
                 "--expire-time=30000", "--", title, body],
                check=True,
            )
            notified[key] = now.timestamp()

    expiry = now.timestamp() - 2 * 24 * 3600
    state_file.write_text(json.dumps({k: v for k, v in notified.items() if v > expiry}))


if __name__ == "__main__":
    main()
