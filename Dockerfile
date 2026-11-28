FROM alpine:3.20
# yt-dlp (via pip, so it stays current — Alpine's packaged version lags and
# YouTube breaks old extractors) lets the loop video come from a YouTube
# URL as well as Google Drive; see entrypoint.sh download_video().
RUN apk add --no-cache ffmpeg python3 curl py3-pip && \
    pip install --break-system-packages --no-cache-dir yt-dlp
WORKDIR /app
COPY entrypoint.sh /app/entrypoint.sh
RUN chmod +x /app/entrypoint.sh
# Koyeb sets $PORT; the health server listens there so keep-alive pings
# stop the free instance scaling to zero.
CMD ["/app/entrypoint.sh"]
