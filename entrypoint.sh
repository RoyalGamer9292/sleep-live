#!/bin/sh
# 432Hz Deep Sleep — 24/7 loop stream from a Koyeb free container.
# Env vars (set in Koyeb dashboard, never commit them):
#   STREAM_KEY  - YouTube stream key (Studio > Go live > Streaming software)
#   VIDEO1_URL  - public download URL of video 1 MP4 (GitHub Release asset)
#   VIDEO2_URL  - public download URL of video 2 MP4 (GitHub Release asset)
set -e
echo "downloading videos..."
curl -L -o /tmp/v1.mp4 "$VIDEO1_URL"
curl -L -o /tmp/v2.mp4 "$VIDEO2_URL"
ls -lh /tmp/v1.mp4 /tmp/v2.mp4
printf "file '/tmp/v1.mp4'\nfile '/tmp/v2.mp4'\n" > /tmp/playlist.txt
# tiny HTTP server so UptimeRobot pings keep the free instance awake
python3 -m http.server "${PORT:-8000}" --directory /tmp >/tmp/http.log 2>&1 &
RTMP="rtmp://a.rtmp.youtube.com/live2/$STREAM_KEY"
# restart ffmpeg every 11h so each live session stays under 12h
# (YouTube counts watch time from replays < 12h toward the 4,000 hours)
while true; do
  echo "[$(date '+%d %b %H:%M')] starting stream (11h session)..."
  timeout 39600 ffmpeg -hide_banner -loglevel error -re \
    -f concat -safe 0 -stream_loop -1 -i /tmp/playlist.txt \
    -c copy -f flv "$RTMP" || true
  echo "[$(date '+%d %b %H:%M')] session ended, restarting in 20s..."
  sleep 20
done
