"""End to end test of scripts/bluetooth_agent.py, on the private bus of ./run.sh --sandbox.

A fake BlueZ (tests/fake_bluez.py) on the sandbox bus registers the agent and sends it
four requests. A paired device's service request is allowed at once; the others show as
island activities and are answered the way the shell answers them, on the helper's
stdin: the code confirmed, a bad PIN then a good one, and the pairing request refused.
Skipped when dbus-run-session or the Python D-Bus modules are missing.
"""
import json
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

try:
    import dbus  # noqa: F401
    from gi.repository import GLib  # noqa: F401
    HAVE_MODULES = True
except ImportError:
    HAVE_MODULES = False

# Runs in the sandbox. The agent reads the shell's answers from a pipe held open on fd 4.
SCENARIO = r"""
mkfifo "$WORK/in"
exec 4<>"$WORK/in"
ISLAND_AGENT_BLUEZ_BUS=session python3 scripts/bluetooth_agent.py <&4 > "$WORK/agent.log" &
agent=$!
python3 tests/fake_bluez.py "$WORK/bluez.log" &
bluez=$!
for _ in $(seq 100); do
    [ "$(grep -c '"type": "request"' "$WORK/agent.log")" -ge 3 ] && break
    sleep 0.1
done
id_of() { python3 -c 'import json,sys
for line in open(sys.argv[1]):
    d = json.loads(line)
    if d.get("type") == "request" and d["kind"] == sys.argv[2]:
        print(d["id"])' "$WORK/agent.log" "$1"; }
sleep 0.5
echo "{\"cmd\": \"accept\", \"id\": \"$(id_of confirm)\"}" >&4
echo "{\"cmd\": \"accept\", \"id\": \"$(id_of pin)\", \"value\": \"12 34\"}" >&4
sleep 0.3
echo "{\"cmd\": \"accept\", \"id\": \"$(id_of pin)\", \"value\": \"0000\"}" >&4
echo "{\"cmd\": \"reject\", \"id\": \"$(id_of authorize)\"}" >&4
wait "$bluez"
sleep 0.5
kill "$agent"
wait "$agent"
exit 0
"""


@unittest.skipUnless(shutil.which("dbus-run-session"), "dbus-run-session not found")
@unittest.skipUnless(HAVE_MODULES, "python3-dbus or PyGObject not installed")
class BluetoothAgentSandboxTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.mkdtemp(prefix="bt-agent-sandbox-test.")
        log = os.path.join(cls.work, "activities.jsonl")
        env = dict(os.environ, ISLAND_SANDBOX_LOG=log, WORK=cls.work)
        result = subprocess.run(
            [os.path.join(ROOT, "run.sh"), "--sandbox", "bash", "-c", SCENARIO],
            cwd=ROOT, env=env, capture_output=True, text=True, timeout=60,
        )
        if result.returncode != 0:
            raise AssertionError("sandbox run failed (%d):\n%s" % (result.returncode, result.stderr))

        def lines(name):
            with open(os.path.join(cls.work, name)) as f:
                return [json.loads(line) for line in f if line.strip()]

        cls.results = {r["call"]: r for r in lines("bluez.log")}
        cls.agent = lines("agent.log")
        cls.activity_lists = [entry["activities"] for entry in lines("activities.jsonl")]

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.work, ignore_errors=True)

    def test_registered(self):
        self.assertIn({"type": "status", "state": "active"}, self.agent)

    def test_paired_device_service_allowed_without_asking(self):
        self.assertTrue(self.results["service-paired"]["ok"])
        kinds = [e["kind"] for e in self.agent if e.get("type") == "request"]
        self.assertNotIn("service", kinds)

    def test_confirmed(self):
        self.assertTrue(self.results["confirm"]["ok"])

    def test_bad_pin_refused_then_good_one_sent(self):
        self.assertTrue(any(e.get("type") == "error" for e in self.agent))
        self.assertEqual(self.results["pin"], {"call": "pin", "ok": True, "value": ["0000"]})

    def test_rejected(self):
        self.assertEqual(self.results["authorize"]["error"], "org.bluez.Error.Rejected")

    def test_requests_shown_in_island_then_removed(self):
        titles = {a["title"] for activities in self.activity_lists for a in activities}
        self.assertIn("Pair with Phone?", titles)
        self.assertIn("Pair with Phone", titles)
        self.assertEqual(self.activity_lists[-1], [])

    def test_confirm_shows_code(self):
        texts = {a["text"] for activities in self.activity_lists for a in activities}
        self.assertIn("Check that it shows 004821", texts)


if __name__ == "__main__":
    unittest.main()
