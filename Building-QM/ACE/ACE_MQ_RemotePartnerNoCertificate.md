# ACE → MQ TLS: "Remote Partner Sent No Certificate"

## Who Is the "Remote Partner"?

The error appears in the **MQ pod log** — so MQ is describing what the **remote client (ACE)** did:

```
MQ pod log:
"the remote partner sent no certificate"
      │
      └── "remote partner" = ACE (the client connecting to MQ)
```

| Log location | "Remote partner" means |
|---|---|
| **MQ pod log** | **ACE** (the client) |
| **ACE log** (BIP2677E) | **MQ** (the server) |

---

## What Is Actually Happening

```
ACE (client)              MQ (server)
     │                         │
     │──── TLS ClientHello ───▶│
     │◀─── TLS ServerHello ────│
     │◀─── Server Certificate ─│  ✅ MQ sends its cert
     │◀─── CertificateRequest ─│  MQ asks: "give me your cert" (SSLCAUTH=REQUIRED)
     │                         │
     │──── (no certificate) ───▶│  ❌ ACE sends nothing
     │                         │
     │                    MQ logs:
     │               "remote partner sent
     │                no certificate"
     │                    │
     │◀─── Handshake FAIL ─┘
```

ACE is **not sending its client certificate** to MQ during the TLS handshake.

---

## Root Causes

| Cause | How to Check |
|---|---|
| ACE keystore has **no personal cert/private key** (only a CA trust cert) | `runmqakm -cert -list` — look for a personal cert |
| `mqKeyRepository` path is wrong so ACE loads **no keystore at all** | `oc exec` into ACE pod and verify file exists |
| Wrong password so ACE **cannot open** the keystore | Re-register `brokerRegistry` password via `mqsisetdbparms` |
| The `.p12` file only contains the **CA cert**, not ACE's own cert + private key | Recreate the `.p12` with the client private key included |

---

## Step 1 — Verify ACE Keystore Has a Personal Certificate

```bash
runmqakm -cert -list -db ace-keys.kdb -stashed
```

The output must show a **personal cert** (one that has a private key), not just signer/CA certs:

```
Label                    Key Size  Created      Expires
-----------------------  --------  -----------  -----------
ace-client-cert          2048      2024-01-01   2026-01-01  ← personal cert ✅
aceqm-server-cert        2048      2024-01-01   2026-01-01  ← signer/CA cert (trust only)
```

If you only see signer certs, ACE has **nothing to send** to MQ when MQ requests a client certificate.

---

## Step 2 — Fix: Add ACE Client Cert + Private Key to the Keystore

```bash
# Import ACE client private key + certificate into the keystore
runmqakm -cert -import \
  -file ace-client.p12 \
  -pw <p12-password> \
  -db ace-keys.kdb \
  -stashed

# Verify the personal cert is now listed
runmqakm -cert -list -db ace-keys.kdb -stashed
```

---

## Step 3 — Re-upload the Updated Keystore on OpenShift

```bash
# Delete the old Configuration CR
oc delete configuration ace-mq-keystore -n <namespace>

# Re-create with the updated keystore file
cat <<EOF | oc apply -f -
apiVersion: appconnect.ibm.com/v1beta1
kind: Configuration
metadata:
  name: ace-mq-keystore
  namespace: <namespace>
spec:
  type: keystore
  data: $(base64 -w0 < ace-keys.kdb)
EOF
```

Then restart the ACE pod to pick up the new keystore:
```bash
oc rollout restart deployment <integrationserver-name> -n <namespace>
```

---

## What the ACE Keystore Must Contain

```
ace-keys.kdb  (or ace-keys.p12)
    ├── ACE client private key + certificate   ← sent TO MQ (proves ACE's identity)
    └── MQ Queue Manager CA certificate        ← used to TRUST MQ's server cert
```

Both must be present. A keystore with only the CA cert will cause this exact error.

---

## Full TLS Handshake Reference

```
ACE (client)                    MQ (server)
     │                               │
     │──── ClientHello ─────────────▶│
     │◀─── ServerHello ──────────────│
     │◀─── Server Certificate ───────│  MQ proves its identity to ACE
     │◀─── CertificateRequest ───────│  MQ demands ACE's cert (SSLCAUTH=REQUIRED)
     │──── Client Certificate ──────▶│  ACE proves its identity to MQ  ← must exist
     │──── ClientKeyExchange ───────▶│
     │──── Finished ────────────────▶│
     │◀─── Finished ─────────────────│
     │                               │
     │════ Encrypted MQ traffic ═════│  ✅ Connection established
```

---

## Related MQRC Errors

| MQRC | Meaning | Cause |
|---|---|---|
| `2381` | `MQRC_KEY_REPOSITORY_ERROR` | Keystore not found or wrong password |
| `2393` | `MQRC_SSL_INITIALIZATION_ERROR` | Keystore has no personal cert / private key |
| `2398` | `MQRC_SSL_PEER_NAME_MISMATCH` | ACE cert DN does not match `SSLPEER` on channel |
| `2059` | `MQRC_Q_MGR_NOT_AVAILABLE` | MQ does not trust ACE's CA cert |
