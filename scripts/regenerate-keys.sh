#!/usr/bin/env bash
# Regenerate lab keys and print what to paste into wg0.conf / peer configs.
set -euo pipefail

umask 077
SERVER_PRIV=$(wg genkey)
SERVER_PUB=$(echo "$SERVER_PRIV" | wg pubkey)
CLIENT_PRIV=$(wg genkey)
CLIENT_PUB=$(echo "$CLIENT_PRIV" | wg pubkey)
TEST_PRIV=$(wg genkey)
TEST_PUB=$(echo "$TEST_PRIV" | wg pubkey)

cat <<EOF
Paste into wireguard-server/config/wg0.conf:
  Server PrivateKey = $SERVER_PRIV
  Peer1 PublicKey   = $CLIENT_PUB
  Peer2 PublicKey   = $TEST_PUB

peer1.conf:
  PrivateKey = $CLIENT_PRIV
  Peer PublicKey = $SERVER_PUB

peer-test.conf:
  PrivateKey = $TEST_PRIV
  Peer PublicKey = $SERVER_PUB
EOF