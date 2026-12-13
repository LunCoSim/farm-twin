"""Small client for the local Lunar simulation command API."""

import json
import urllib.error
import urllib.request


class LunCoSim:
    def __init__(self, port=4317):
        if not 1 <= port <= 65535:
            raise ValueError("API port out of range")
        self.base = f"http://127.0.0.1:{port}/api"

    def request(self, endpoint, body=None, timeout=20):
        data = None if body is None else json.dumps(body, allow_nan=False).encode()
        request = urllib.request.Request(self.base + endpoint, data,
                                         {"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                reply = json.load(response)
        except urllib.error.HTTPError as error:
            raise RuntimeError(error.read().decode(errors="replace")) from error
        if reply.get("error"):
            raise RuntimeError(reply["error"])
        return reply.get("data", reply)

    def command(self, name, *, request_timeout=20, **params):
        return self.request("/commands", {"type": "ExecuteCommand", "command": name,
                                          "params": params}, timeout=request_timeout)
