#!/bin/sh
# 432Hz Deep Sleep — 24/7 loop stream from a free container (Koyeb / Render).
# Env vars (set in the service dashboard, never commit them):
#   STREAM_KEY  - YouTube stream key (Studio > Go live > Streaming software)
#   VIDEO1_URL  - URL of the live video, either a Google Drive direct
#                 download link (https://drive.google.com/uc?export=download&id=<FILE_ID>,
#                 file shared as "Anyone with the link") or a YouTube watch
#                 URL (https://www.youtube.com/watch?v=<ID> or https://youtu.be/<ID>).
#                 Drive links use the confirm-token flow below; a single
#                 YouTube link streams via pipe (no download, see
#                 stream_youtube); two different YouTube links are
#                 downloaded with yt-dlp (best 1080p mp4, or best mp4).
#   VIDEO2_URL  - same as VIDEO1_URL when only ONE video loops
#                 (set a different URL to loop two videos)
#   LOOP_RESTART_PAUSE_SEC - pause (seconds) between 11h sessions so YouTube
#                 ends the old live event before the reconnect starts a new
#                 one. Default 600 (10 min). Set 0 for continuous mode
#                 (no pause — use after monetization, when restarts are unneeded).
set -e

# Trim accidental whitespace from pasted env vars (a trailing space in
# VIDEO2_URL silently breaks the PIPE_MODE equality test below, and a
# trailing space in STREAM_KEY breaks the RTMP URL). URLs and keys never
# contain spaces, so stripping all whitespace is safe.
VIDEO1_URL=$(printf '%s' "$VIDEO1_URL" | tr -d '[:space:]')
VIDEO2_URL=$(printf '%s' "$VIDEO2_URL" | tr -d '[:space:]')
STREAM_KEY=$(printf '%s' "$STREAM_KEY" | tr -d '[:space:]')

is_mp4() {
  ffprobe -v error -show_entries format=format_name -of csv=p=0 "$1" 2>/dev/null | grep -qi mp4
}

# Google Drive shows a "virus scan" warning page for files > 100 MB.
# The real file only downloads after a confirm step (cookie or uuid).
download_drive() { # $1 = url, $2 = out
  local url="$1" out="$2" confirm uuid i
  i=1
  while [ "$i" -le 3 ]; do
    echo "download attempt $i: $out"
    rm -f /tmp/cookies.txt /tmp/dl_page.html
    curl -s -c /tmp/cookies.txt -L "$url" -o /tmp/dl_page.html
    if is_mp4 /tmp/dl_page.html; then
      mv /tmp/dl_page.html "$out"; return 0
    fi
    # attempt A: download_warning cookie value
    confirm=$(awk '$6 ~ /download_warning/ {print $7}' /tmp/cookies.txt 2>/dev/null | tail -1)
    if [ -n "$confirm" ]; then
      curl -s -L -b /tmp/cookies.txt "${url}&confirm=${confirm}" -o "$out"
      if is_mp4 "$out"; then return 0; fi
    fi
    # attempt B: confirm=t + uuid from the warning page's hidden form fields
    # (Drive serves the warning at drive.google.com, the file itself at
    # drive.usercontent.google.com — verified 26 Nov 23:05)
    uuid=$(grep -o 'name="uuid" value="[^"]*"' /tmp/dl_page.html 2>/dev/null | head -1 | sed 's/.*value="//;s/"$//')
    fileid=$(printf '%s' "$url" | sed 's/.*[?&]id=//;s/&.*//')
    if [ -n "$uuid" ] && [ -n "$fileid" ]; then
      curl -s -L -b /tmp/cookies.txt "https://drive.usercontent.google.com/download?id=${fileid}&export=download&confirm=t&uuid=${uuid}" -o "$out"
      if is_mp4 "$out"; then return 0; fi
    fi
    echo "attempt $i failed (not an mp4 yet), retrying in 10s..."
    sleep 10
    i=$((i + 1))
  done
  echo "FATAL: could not download a valid mp4 from $url" >&2
  return 1
}

# YouTube: download the video with yt-dlp (best 1080p mp4, or best mp4).
# Prefer H.264 video first: the RTMP/FLV ingest path is proven with h264
# (AV1 over RTMP is not guaranteed to be accepted); fall back to any mp4.
# --no-playlist so a watch URL carrying &list=... downloads only the video.
download_youtube() { # $1 = url, $2 = out
  local url="$1" out="$2" i
  i=1
  while [ "$i" -le 3 ]; do
    echo "download attempt $i: $out (yt-dlp)"
    rm -f "$out"
    if yt-dlp --no-playlist \
        -f 'bv*[height<=1080][ext=mp4][vcodec^=avc]+ba[ext=m4a]/bv*[height<=1080][ext=mp4]+ba[ext=m4a]/b[height<=1080][ext=mp4]/b' \
        --merge-output-format mp4 -o "$out" "$url" \
        && is_mp4 "$out"; then
      return 0
    fi
    echo "attempt $i failed (not an mp4 yet), retrying in 10s..."
    sleep 10
    i=$((i + 1))
  done
  echo "FATAL: could not download a valid mp4 from $url" >&2
  return 1
}

# Pick the downloader by URL type. Drive keeps the confirm-token flow;
# YouTube watch / youtu.be links go through yt-dlp.
download_video() { # $1 = url, $2 = out
  case "$1" in
    *drive.google.com*) download_drive "$1" "$2" ;;
    *youtube.com/*|*youtu.be/*) download_youtube "$1" "$2" ;;
    *) echo "FATAL: unsupported VIDEO URL (need drive.google.com or youtube.com/youtu.be): $1" >&2; return 1 ;;
  esac
}

# YouTube single-video loop: stream WITHOUT downloading the file.
# Render's free disk cannot hold a 15 GB download, so yt-dlp passes the
# direct googlevideo URLs to its merger, which muxes to stdout as MKV
# (streamable — mp4-to-stdout would need faststart). ffmpeg reads the
# MKV from stdin and copies h264+aac to RTMP. Verified 28 Nov: a 45s
# pipe test of V8 produced valid 1080p h264 + AAC with zero disk use.
# One pipe = one full playthrough (~11h for V8), which matches the 11h
# session timeout; the loop restarts it next session. The 11h limit is
# enforced on ffmpeg (timeout kills it, the pipe breaks, yt-dlp dies on
# SIGPIPE). A fast failure (<60s, e.g. yt-dlp bot-check) is retried 3x;
# a real session is never retried mid-session.
stream_youtube() { # $1 = url, $2 = rtmp
  local url="$1" rtmp="$2" attempt started now
  attempt=1
  while [ "$attempt" -le 3 ]; do
    echo "stream attempt $attempt (pipe, no download): $url"
    started=$(date +%s)
    yt-dlp --no-playlist \
      -f 'bv*[height<=1080][ext=mp4][vcodec^=avc]+ba[ext=m4a]/bv*[height<=1080][ext=mp4]+ba[ext=m4a]/b[height<=1080][ext=mp4]/b' \
      --merge-output-format mkv -o - "$url" \
      | timeout 39600 ffmpeg -hide_banner -loglevel info -re -i - -c copy -f flv "$rtmp"
    now=$(date +%s)
    if [ $((now - started)) -ge 60 ]; then
      return 0
    fi
    echo "pipe failed fast after $((now - started))s, retrying in 10s..."
    sleep 10
    attempt=$((attempt + 1))
  done
  echo "FATAL: pipe failed 3 times fast — giving up this session" >&2
  return 1
}

# A single YouTube video loops via pipe (no /tmp download). Any other
# combination (Drive, or two different videos) uses the download +
# concat path, which needs local files.
PIPE_MODE=0
case "$VIDEO1_URL" in
  *youtube.com/*|*youtu.be/*)
    if [ -z "$VIDEO2_URL" ] || [ "$VIDEO2_URL" = "$VIDEO1_URL" ]; then
      PIPE_MODE=1
    fi
    ;;
esac
# Diagnostic: show which path was taken and confirm the key is present
# (key length only — never print the key itself).
echo "config: PIPE_MODE=$PIPE_MODE video1=$VIDEO1_URL video2_set=$([ -n "$VIDEO2_URL" ] && echo yes || echo no) stream_key_len=${#STREAM_KEY}"
if [ "$PIPE_MODE" = "1" ]; then
  echo "pipe mode: streaming $VIDEO1_URL without downloading"
else
  echo "downloading videos..."
  download_video "$VIDEO1_URL" /tmp/v1.mp4
  if [ -n "$VIDEO2_URL" ] && [ "$VIDEO2_URL" != "$VIDEO1_URL" ]; then
    download_video "$VIDEO2_URL" /tmp/v2.mp4
    printf "file '/tmp/v1.mp4'\nfile '/tmp/v2.mp4'\n" > /tmp/playlist.txt
  else
    printf "file '/tmp/v1.mp4'\nfile '/tmp/v1.mp4'\n" > /tmp/playlist.txt
  fi
  ls -lh /tmp/v1.mp4 /tmp/v2.mp4 2>/dev/null || ls -lh /tmp/v1.mp4
fi
# tiny HTTP server so UptimeRobot pings keep the free instance awake
python3 -m http.server "${PORT:-8000}" --directory /tmp >/tmp/http.log 2>&1 &
RTMP="rtmp://a.rtmp.youtube.com/live2/$STREAM_KEY"
# restart ffmpeg every 11h so each live session stays under 12h
# (YouTube counts watch time from replays < 12h toward the 4,000 hours),
# then PAUSE before reconnecting: an immediate reconnect resumes the SAME
# live event, so the event would keep growing past 12h. The pause lets
# YouTube end the old event, so the reconnect starts a NEW live event.
# LOOP_RESTART_PAUSE_SEC (default 600 = 10 min); 0 = no pause (continuous).
PAUSE="${LOOP_RESTART_PAUSE_SEC:-600}"
while true; do
  echo "[$(date '+%d %b %H:%M')] starting stream (11h session)..."
  if [ "$PIPE_MODE" = "1" ]; then
    stream_youtube "$VIDEO1_URL" "$RTMP" || true
  else
    timeout 39600 ffmpeg -hide_banner -loglevel info -re \
      -f concat -safe 0 -stream_loop -1 -i /tmp/playlist.txt \
      -c copy -f flv "$RTMP" || true
  fi
  if [ "$PAUSE" -gt 0 ] 2>/dev/null; then
    echo "[$(date '+%d %b %H:%M')] session ended, pausing ${PAUSE}s so YouTube ends the old event..."
    sleep "$PAUSE"
  else
    echo "[$(date '+%d %b %H:%M')] session ended, restarting immediately (no pause)..."
  fi
done
