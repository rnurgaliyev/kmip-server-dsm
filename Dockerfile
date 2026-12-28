# Alpine 3.23, pinned by digest. Update the digest together with the tag.
FROM alpine:3.23@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2

RUN apk add --no-cache python3 py3-pip openssl

COPY requirements.txt .

# requirements.txt pins every package by version and hash (see
# requirements.in). The build dependencies are only needed on platforms
# without prebuilt wheels.
RUN apk add --no-cache --virtual build-deps \
    python3-dev openssl-dev libffi-dev musl-dev gcc rust cargo && \
    pip install --no-cache-dir --require-hashes -r requirements.txt \
        --break-system-packages && \
    apk del build-deps

RUN mkdir -p /etc/pykmip/policy /var/lib/certs /var/lib/state

COPY assets/server.conf /etc/pykmip

COPY assets/policy.json /etc/pykmip/policy

COPY config.sh /etc/pykmip

COPY assets/init.sh /bin/init.sh

RUN chmod 755 /bin/init.sh

EXPOSE 5696

ENTRYPOINT ["/bin/init.sh"]
