#!/usr/bin/env python3
"""Act like the Jellyfin dashboard against the Apple TV's session (development aid).

  JF_USER=name JF_PASSWORD=secret tools/remote.py <server-url> [command [arg]]

With no command, lists this app's sessions on the server: whether each can be remote
controlled, what it's playing, position and pause state. Commands:
  msg TEXT | play ITEM_IDS | seek SECONDS | PlayPause | Pause | Unpause | Stop | NextTrack | PreviousTrack
The script signs in as its own device ("jftv-remote-tool") and signs out when done.
"""
import json, os, sys, urllib.request

CLIENT = "Jellyfin for Apple TV 3"
DEV = 'MediaBrowser Client="jftv-remote-tool", Device="dev", DeviceId="jftv-remote-tool", Version="1.0"'

def main():
    if len(sys.argv) < 2 or not os.environ.get("JF_USER"):
        sys.exit(__doc__)
    base = sys.argv[1].rstrip("/")
    auth = DEV

    def req(method, path, body=None):
        r = urllib.request.Request(base + path, method=method,
                                   data=json.dumps(body).encode() if body is not None else None,
                                   headers={"Authorization": auth, "Content-Type": "application/json"})
        with urllib.request.urlopen(r, timeout=10) as resp:
            d = resp.read()
            return json.loads(d) if d else resp.status

    login = req("POST", "/Users/AuthenticateByName", {"Username": os.environ["JF_USER"], "Pw": os.environ.get("JF_PASSWORD", "")})
    auth = f'{DEV}, Token="{login["AccessToken"]}"'
    try:
        sessions = [s for s in req("GET", "/Sessions") if s.get("Client") == CLIENT]
        if len(sys.argv) == 2:
            for s in sessions:
                np, ps = s.get("NowPlayingItem") or {}, s.get("PlayState") or {}
                print(f'{s["UserName"]} device={s["DeviceId"][:8]} remote={s.get("SupportsRemoteControl")} '
                      f'playing={np.get("Name")!r} pos={(ps.get("PositionTicks") or 0) / 1e7:.1f}s '
                      f'paused={ps.get("IsPaused")} method={ps.get("PlayMethod")}')
            return
        live = [s for s in sessions if s.get("SupportsRemoteControl")]
        if not live:
            sys.exit("no remote-controllable Apple TV session on this server")
        sid, cmd, arg = live[0]["Id"], sys.argv[2], (sys.argv[3] if len(sys.argv) > 3 else "")
        if cmd == "msg":
            print(req("POST", f"/Sessions/{sid}/Message", {"Header": "Dashboard", "Text": arg, "TimeoutMs": 5000}))
        elif cmd == "seek":
            print(req("POST", f"/Sessions/{sid}/Playing/Seek?seekPositionTicks={int(float(arg) * 1e7)}"))
        elif cmd == "play":
            print(req("POST", f"/Sessions/{sid}/Playing?playCommand=PlayNow&itemIds={arg}"))
        else:
            print(req("POST", f"/Sessions/{sid}/Playing/{cmd}"))
    finally:
        req("POST", "/Sessions/Logout")

if __name__ == "__main__":
    main()
