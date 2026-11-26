FROM alpine:3.20
RUN apk add --no-cache ffmpeg python3 curl
WORKDIR /app
COPY entrypoint.sh /app/entrypoint.sh
RUN chmod +x /app/entrypoint.sh
# Koyeb sets $PORT; the health server listens there so keep-alive pings
# stop the free instance scaling to zero.
CMD ["/app/entrypoint.sh"]
