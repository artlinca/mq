# ACE — Setting a Password for `mqKeyRepository` (PKCS12)

## Overview

`mqKeyRepository` in `server.conf.yaml` is used to configure the MQ client keystore
for ACE to:
- Send an **ACE client certificate** to the MQ server (mutual TLS)
- **Trust the MQ server** via a CA certificate in the truststore

The `server.conf.yaml` never holds the actual password — it uses a **reserved alias**
called `brokerRegistry` which is hardcoded by ACE for this purpose.

```
server.conf.yaml
  mqKeyRepository: '/home/aceuser/keystores/ace-keys.p12'
                              │
                              ▼
              mqsisetdbparms / setdbparms.txt
                alias: brokerRegistry
                stores the actual .p12 password
```

---

## `server.conf.yaml` Configuration

```yaml
BrokerRegistry:
  mqKeyRepository: '/home/aceuser/keystores/ace-keys.p12'
```

> No additional password field is needed in `server.conf.yaml`.
> The alias `brokerRegistry` is **hardcoded** by ACE — do not change it.

---

## On-Premises / ACE Toolkit (Windows / Linux)

```bash
mqsisetdbparms -w <work-dir> \
  -n brokerRegistry \
  -u ignore \
  -p <your-p12-password>
```

**Windows Toolkit example:**

```bash
mqsisetdbparms -w "C:\Users\arthur\IBM\ACET13\workspace\TEST_SERVER" ^
  -n brokerRegistry ^
  -u ignore ^
  -p MyP12Password123
```

> `-u` (username) is required by the command syntax but **ignored** for keystore
> passwords — use any placeholder value such as `ignore` or `dummy`.

**Verify it was stored:**

```bash
mqsireportdbparms -w <work-dir> -n brokerRegistry
```

---

## On OpenShift / Containers — `setdbparms.txt`

### `setdbparms.txt` format

```
brokerRegistry ignore MyP12Password123
```

One entry per line: `<aliasName> <username> <password>`

---

## Full Setup on OpenShift

### Step 1 — Upload the `.p12` as a Keystore Configuration CR

```bash
cat <<EOF | oc apply -f -
apiVersion: appconnect.ibm.com/v1beta1
kind: Configuration
metadata:
  name: ace-mq-keystore
  namespace: <namespace>
spec:
  type: keystore
  data: $(base64 -w0 < ace-keys.p12)
EOF
```

> The operator automatically places the file at `/home/aceuser/keystores/ace-keys.p12`

---

### Step 2 — Create the `server.conf.yaml` Configuration CR

```yaml
# server.conf.yaml
BrokerRegistry:
  mqKeyRepository: '/home/aceuser/keystores/ace-keys.p12'
```

```bash
cat <<EOF | oc apply -f -
apiVersion: appconnect.ibm.com/v1beta1
kind: Configuration
metadata:
  name: ace-serverconf
  namespace: <namespace>
spec:
  type: serverconf
  data: $(base64 -w0 < server.conf.yaml)
EOF
```

---

### Step 3 — Create the `setdbparms.txt` Configuration CR

```bash
cat <<EOF | oc apply -f -
apiVersion: appconnect.ibm.com/v1beta1
kind: Configuration
metadata:
  name: ace-setdbparms
  namespace: <namespace>
spec:
  type: setdbparms
  data: $(echo -n "brokerRegistry ignore MyP12Password123" | base64 -w0)
EOF
```

---

### Step 4 — Reference All Configurations in the `IntegrationServer` CR

```yaml
apiVersion: appconnect.ibm.com/v1beta1
kind: IntegrationServer
metadata:
  name: message-mover
  namespace: <namespace>
spec:
  configurations:
    - ace-mq-keystore     # .p12 file → /home/aceuser/keystores/ace-keys.p12
    - ace-serverconf      # server.conf.yaml with mqKeyRepository path
    - ace-setdbparms      # password for the .p12 via brokerRegistry alias
```

---

## Summary

| What | Value |
|---|---|
| `server.conf.yaml` setting | `mqKeyRepository: '/home/aceuser/keystores/ace-keys.p12'` |
| Reserved alias name | `brokerRegistry` (hardcoded — do not change) |
| On-prem command | `mqsisetdbparms -n brokerRegistry -u ignore -p <password>` |
| OCP `setdbparms.txt` entry | `brokerRegistry ignore <password>` |
| Keystore file location (OCP) | `/home/aceuser/keystores/<filename>` (auto-mounted by operator) |

---

## Notes

- The `.p12` file must contain both the **ACE client private key + certificate** (for mutual TLS)
  and optionally the **MQ CA certificate** (for trusting the MQ server).
- If you separate them, use `mqKeyRepository` for the client cert and a separate
  truststore for the CA — both can reference the same `brokerRegistry` alias.
- For **CMS/KDB format** (IBM MQ native), use a `.sth` stash file instead of
  `setdbparms` — the stash file is automatically read by MQ.
