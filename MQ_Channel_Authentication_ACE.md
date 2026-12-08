# MQ Channel Authentication — ACE / ACE Toolkit

## Overview

When ACE connects to an IBM MQ queue manager, authentication goes through **three independent layers**:

```
ACE Client
    │
    ├─ 1. TLS Handshake        (SSLCIPH, SSLCAUTH, SSLPEER)
    ├─ 2. Channel Auth Rules   (CHLAUTH - SSLPEERMAP, USERMAP, BLOCKUSER)
    └─ 3. Connection Auth      (CONNAUTH - AUTHINFO, MCAUSER)
```

---

## Layer 1 — TLS (Transport Security)

Controlled on the **SVRCONN channel**:

```bash
DISPLAY CHANNEL(ACE.SVRCONN) SSLCIPH SSLCAUTH SSLPEER
```

| Attribute | Values | Meaning |
|---|---|---|
| `SSLCIPH` | e.g. `ECDHE_RSA_AES_256_GCM_SHA384` | Cipher spec — if set, TLS is required |
| `SSLCAUTH` | `REQUIRED` / `OPTIONAL` | Whether client must present a certificate |
| `SSLPEER` | DN string or blank | Old-style peer DN check (deprecated, use CHLAUTH instead) |

### `SSLCAUTH(OPTIONAL)` + no `SSLPEER`
- MQ **accepts the connection** even without a client certificate
- TLS encrypts the channel but does **not** authenticate the client via cert
- MQ falls through to Layer 3 to determine the user identity

---

## Layer 2 — Channel Authentication Rules (CHLAUTH)

```bash
DISPLAY QMGR CHLAUTH      # check if enabled
DISPLAY CHLAUTH(*)        # list all rules
```

Rules are evaluated **top-down by priority** (lowest number = highest priority).

### Rule Types

#### SSLPEERMAP — Map by TLS certificate DN
```bash
SET CHLAUTH('ACE.SVRCONN') TYPE(SSLPEERMAP) +
  SSLPEER('CN=ACEClient,OU=App,O=Demo,C=CA') +
  USERSRC(MAP) +
  MCAUSER('mqaceuser') +
  ACTION(ADD)
```
> Client presenting that exact cert DN → runs as `mqaceuser`

#### USERMAP — Map by asserted user ID
```bash
SET CHLAUTH('ACE.SVRCONN') TYPE(USERMAP) +
  CLNTUSER('aceuser') +
  USERSRC(MAP) +
  MCAUSER('mqaceuser') +
  ACTION(ADD)
```
> Client asserting user ID `aceuser` → runs as `mqaceuser`

#### BLOCKUSER — Block specific users
```bash
SET CHLAUTH('ACE.SVRCONN') TYPE(BLOCKUSER) +
  USERLIST('nobody','guest') +
  ACTION(ADD)
```

#### ADDRESSMAP — Allow/block by IP address
```bash
SET CHLAUTH('ACE.SVRCONN') TYPE(ADDRESSMAP) +
  ADDRESS('10.0.0.*') +
  USERSRC(MAP) +
  MCAUSER('mqaceuser') +
  ACTION(ADD)
```

---

## Layer 3 — Connection Authentication (CONNAUTH) & MCAUSER

When no CHLAUTH rule maps the user explicitly, MQ resolves the identity in this order:

```
1. CHLAUTH rule sets MCAUSER explicitly        → use that user
        ↓ (if no CHLAUTH rule matches)
2. SVRCONN channel has MCAUSER set             → use that user
        ↓ (if MCAUSER is blank)
3. Client asserts a user ID (CONNAUTH)         → use asserted user (if CONNAUTH allows)
        ↓ (if no assertion)
4. OS user running the ACE process             → use that OS user
```

> **Note:** When `SSLCAUTH(OPTIONAL)` and `SSLPEER` is empty and no CHLAUTH rule matches,
> MQ uses the **OS user that runs the ACE process** to authenticate.

---

## Full Scenario Examples

### Scenario A — No TLS, No Auth (Dev/Test only)

```bash
# Channel config
ALTER CHANNEL(ACE.SVRCONN) CHLTYPE(SVRCONN) +
  SSLCIPH(' ') +
  MCAUSER(' ')

# Disable CHLAUTH (NOT recommended for production)
ALTER QMGR CHLAUTH(DISABLED)
```

> ACE connects with the **OS user running the ACE process**.

---

### Scenario B — TLS Encryption Only, No Client Cert (`SSLCAUTH(OPTIONAL)`)

```bash
# Channel
ALTER CHANNEL(ACE.SVRCONN) CHLTYPE(SVRCONN) +
  SSLCIPH(ECDHE_RSA_AES_256_GCM_SHA384) +
  SSLCAUTH(OPTIONAL) +
  MCAUSER(' ')

# CHLAUTH — allow all addresses, map to fixed MQ user
SET CHLAUTH('ACE.SVRCONN') TYPE(ADDRESSMAP) +
  ADDRESS('*') +
  USERSRC(MAP) +
  MCAUSER('mqaceuser') +
  ACTION(ADD)
```

> Connection is **encrypted** but client cert not required.
> All connections run as `mqaceuser` regardless of OS user.

---

### Scenario C — Mutual TLS (`SSLCAUTH(REQUIRED)`) + Certificate Mapping

```bash
# Channel
ALTER CHANNEL(ACE.SVRCONN) CHLTYPE(SVRCONN) +
  SSLCIPH(ECDHE_RSA_AES_256_GCM_SHA384) +
  SSLCAUTH(REQUIRED) +
  MCAUSER(' ')

# CHLAUTH — map cert DN to MQ user
SET CHLAUTH('ACE.SVRCONN') TYPE(SSLPEERMAP) +
  SSLPEER('CN=ACEClient,OU=App,O=Demo,C=CA') +
  USERSRC(MAP) +
  MCAUSER('mqaceuser') +
  ACTION(ADD)
```

> ACE **must** present a client certificate.
> Only clients with that exact DN are allowed.
> They run as `mqaceuser`.

ACE `server.conf.yaml`:
```yaml
BrokerRegistry:
  mqKeyRepository: '/home/aceuser/keystores/ace-client-certs'
  # KDB must contain:
  # - ACE's own private key + certificate (CN=ACEClient,OU=App,O=Demo,C=CA)
  # - QM's public certificate (trusted CA)
```

Create the KDB keystore:
```bash
# Create KDB
runmqakm -keydb -create \
  -db /home/aceuser/keystores/ace-client-certs.kdb \
  -pw MyKeystorePassword \
  -type cms \
  -stash

# Import QM public certificate (trust)
runmqakm -cert -add \
  -db /home/aceuser/keystores/ace-client-certs.kdb \
  -label qmcert \
  -file /tmp/qm.crt \
  -stashed

# Import ACE client private key + certificate
runmqakm -cert -import \
  -file /tmp/ace-client.p12 \
  -pw <p12-password> \
  -db /home/aceuser/keystores/ace-client-certs.kdb \
  -stashed
```

---

### Scenario D — Username/Password Authentication (CONNAUTH)

```bash
# Define auth info object
DEFINE AUTHINFO(USE.PWOS) +
  AUTHTYPE(IDPWOS) +
  FAILDLAY(10) +
  CHCKLOCL(OPTIONAL) +
  CHCKCLNT(REQUIRED)

# Attach to QM
ALTER QMGR CONNAUTH(USE.PWOS)
REFRESH SECURITY TYPE(CONNAUTH)

# Channel
ALTER CHANNEL(ACE.SVRCONN) CHLTYPE(SVRCONN) +
  SSLCIPH(ECDHE_RSA_AES_256_GCM_SHA384) +
  SSLCAUTH(OPTIONAL)
```

ACE provides credentials via `mqccred.ini`:
```ini
[QueueManager]
Name=EXAMPLEQM
User=mqaceuser
OPW=<encrypted-password>
```

Or via MQEndpoint policy in ACE:
```xml
<userId>mqaceuser</userId>
<password>secret</password>
```

---

## Decision Matrix — What User Does MQ Use?

```
CHLAUTH disabled?
  └─ YES → MCAUSER on channel (if set) OR OS user of ACE process
  └─ NO  → Does a CHLAUTH rule match?
              └─ YES, USERSRC(MAP)      → MCAUSER from the rule
              └─ YES, USERSRC(NOACCESS) → Connection BLOCKED
              └─ YES, USERSRC(CHANNEL)  → MCAUSER on channel (if set) OR OS user
              └─ NO rule matches        → Default CHLAUTH behaviour (usually block)
```

---

## OutboundSNI (Required for OpenShift MQ on port 443)

When connecting through an OpenShift Route (port 443), set `OutboundSNI=HOSTNAME`.

### Option 1 — `server.conf.yaml`
```yaml
BrokerRegistry:
  mqKeyRepository: '/home/aceuser/keystores/my-mqcerts'

MQConnectivity:
  outboundSNI: 'HOSTNAME'
```

### Option 2 — `mqclient.ini`
```ini
SSL:
   OutboundSNI=HOSTNAME
```

### Option 3 — CCDT (`mqccdt.json`)
```json
{
  "channel": [
    {
      "name": "DEV.APP.SVRCONN",
      "clientConnection": {
        "connection": [{ "host": "qm.apps.example.com", "port": 443 }],
        "queueManager": "EXAMPLEQM"
      },
      "transmissionSecurity": {
        "cipherSpecification": "ECDHE_RSA_AES_256_GCM_SHA384",
        "outboundSNI": "HOSTNAME"
      },
      "type": "clientConnection"
    }
  ]
}
```

| Value | When to use |
|---|---|
| `HOSTNAME` | OpenShift Route / SNI proxy (port 443) |
| `CHANNEL` | Standard MQ TLS (default) |

---

## Quick Reference — Verify Everything

```bash
# 1. Check QM-level auth settings
DISPLAY QMGR CHLAUTH CONNAUTH

# 2. Check the channel settings
DISPLAY CHANNEL(ACE.SVRCONN) SSLCIPH SSLCAUTH SSLPEER MCAUSER

# 3. Check CHLAUTH rules for the channel
DISPLAY CHLAUTH('ACE.SVRCONN') ALL

# 4. Check active connections and effective user (after ACE connects)
DISPLAY CONN(*) WHERE(CHANNEL EQ 'ACE.SVRCONN') ALL
# Look at USERID field — that is the effective MQ user

# 5. Check Channel Initiator status
DISPLAY CHINITSTATUS(*)

# 6. Check XMITQ triggering
DISPLAY QLOCAL(MY.XMIT) TRIGGER TRIGTYPE TRIGDPTH INITQ PROCESS
```

---

## Common Errors and Fixes

| Error | Cause | Fix |
|---|---|---|
| `MQRC 2035 (MQRC_NOT_AUTHORIZED)` | OS user not authorized to connect | Grant OAM access: `setmqaut -m QM -t qmgr -p aceuser +connect +inq` |
| `MQRC 2539 (MQRC_CHANNEL_CONFIG_ERROR)` | TLS config mismatch / missing keystore | Set `mqKeyRepository` and `OutboundSNI=HOSTNAME` |
| `MQRC 2538 (MQRC_HOST_NOT_AVAILABLE)` | Wrong hostname/port or firewall | Check connectivity with `openssl s_client -connect host:port` |
| `MQRC 2063 (MQRC_SECURITY_ERROR)` | CHLAUTH blocking the connection | Check `DISPLAY CHLAUTH(*) ALL` for blocking rules |
| `BIP2677E` | ACE failed to connect to MQ | Check MQRC code in the message for root cause |
