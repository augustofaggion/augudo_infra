# Minimal fixture image. Its only job: build fast and exit 0 when run.
# Kept deliberately boring so the test fails ONLY when build/push behavior
# changes — never because of "app" changes.
FROM alpine:3.20

COPY app.sh /app.sh
RUN chmod +x /app.sh

ENTRYPOINT ["/app.sh"]
