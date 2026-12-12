#!/usr/bin/env python3
"""Show what a Jellyfin server says about playing a video with this app's device profile.

  JF_USER=name JF_PASSWORD=secret tools/probe_playback.py <server-url> [item-id]

Without item-id it picks the first few movies/episodes. For each item it prints the file's
streams, the server's PlaybackInfo verdict (direct play / direct stream / transcode and why),
and checks the direct-play URL with a Range request using api_key and with the header.
"""
import json, os, re, sys, urllib.request, urllib.error

DEV = 'MediaBrowser Client="Jellyfin for Apple TV 3", Device="Apple TV", DeviceId="jftv-probe", Version="probe"'

def main():
    if len(sys.argv) < 2 or not os.environ.get("JF_USER"):
        sys.exit(__doc__)
    base = sys.argv[1].rstrip("/")
    auth = DEV

    def req(method, path, body=None, raw=False, headers=None):
        h = {"Authorization": auth, "Content-Type": "application/json"}
        h.update(headers or {})
        r = urllib.request.Request(base + path, method=method,
                                   data=json.dumps(body).encode() if body is not None else None, headers=h)
        try:
            with urllib.request.urlopen(r, timeout=20) as resp:
                d = resp.read(2048) if raw else resp.read()
                return resp.status, dict(resp.headers), (d if raw else (json.loads(d) if d else None))
        except urllib.error.HTTPError as e:
            return e.code, dict(e.headers), e.read(300)

    s, _, info = req("GET", "/System/Info/Public")
    print("server:", info.get("ServerName"), info.get("Version"))
    s, _, login = req("POST", "/Users/AuthenticateByName", {"Username": os.environ["JF_USER"], "Pw": os.environ.get("JF_PASSWORD", "")})
    if s != 200:
        sys.exit(f"login failed {s}")
    auth = f'{DEV}, Token="{login["AccessToken"]}"'
    token, uid = login["AccessToken"], login["User"]["Id"]
    try:
        if len(sys.argv) > 2:
            ids = [sys.argv[2]]
        else:
            _, _, items = req("GET", f"/Users/{uid}/Items?Recursive=true&IncludeItemTypes=Movie,Episode&Limit=6&SortBy=DateCreated&SortOrder=Descending")
            ids = [i["Id"] for i in items["Items"]]
        # Same profile as src/JFAPI.m (stereo AAC, direct play on).
        profile = {
            "Name": "Apple TV 3", "MaxStreamingBitrate": 20000000, "MaxStaticBitrate": 20000000,
            "DirectPlayProfiles": [{"Type": "Video", "Container": "mp4,m4v,mov", "VideoCodec": "h264", "AudioCodec": "aac"}],
            "TranscodingProfiles": [{"Type": "Video", "Container": "ts", "Protocol": "hls", "Context": "Streaming",
                                     "VideoCodec": "h264", "AudioCodec": "aac", "MaxAudioChannels": "2",
                                     "MinSegments": 2, "BreakOnNonKeyFrames": False}],
            "CodecProfiles": [], "ContainerProfiles": [], "SubtitleProfiles": [],
        }
        for iid in ids:
            body = {"UserId": uid, "DeviceProfile": profile, "MaxStreamingBitrate": 20000000, "StartTimeTicks": 0,
                    "EnableDirectPlay": True, "EnableDirectStream": True, "EnableTranscoding": True,
                    "AllowVideoStreamCopy": True, "AllowAudioStreamCopy": True, "AutoOpenLiveStream": True}
            s, _, pb = req("POST", f"/Items/{iid}/PlaybackInfo?userId={uid}", body)
            print("\n=== item", iid, "PlaybackInfo", s)
            if s != 200:
                print(pb)
                continue
            for src in pb.get("MediaSources", []):
                print(f' container={src.get("Container")} DirectPlay={src.get("SupportsDirectPlay")} '
                      f'DirectStream={src.get("SupportsDirectStream")} Transcoding={src.get("SupportsTranscoding")}')
                for st in src.get("MediaStreams", []):
                    if st["Type"] in ("Video", "Audio"):
                        print(f'  {st["Type"]}: codec={st.get("Codec")} profile={st.get("Profile")} level={st.get("Level")} '
                              f'bitdepth={st.get("BitDepth")} {st.get("Width")}x{st.get("Height")} '
                              f'fps={st.get("RealFrameRate")} ch={st.get("Channels")} interlaced={st.get("IsInterlaced")}')
                print("  DirectStreamUrl:", src.get("DirectStreamUrl"))
                print("  TranscodingUrl:", src.get("TranscodingUrl"))
                print("  TranscodeReasons:", src.get("TranscodeReasons"))
                ext = (src.get("Container") or "mp4").split(",")[0]
                for label, path, hdr in (
                    ("api_key ", f'/Videos/{iid}/stream.{ext}?static=true&mediaSourceId={src["Id"]}&api_key={token}', {"Authorization": ""}),
                    ("header  ", f'/Videos/{iid}/stream.{ext}?static=true&mediaSourceId={src["Id"]}', {}),
                ):
                    h = {"Range": "bytes=0-1023"}
                    h.update(hdr)
                    s2, rh, data = req("GET", path, raw=True, headers=h)
                    print(f'  static stream via {label}: HTTP {s2} type={rh.get("Content-Type")} range={rh.get("Content-Range")}')
    finally:
        req("POST", "/Sessions/Logout")

if __name__ == "__main__":
    main()
