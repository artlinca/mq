** Set up channel on QM1 **
DEFINE CHANNEL(QM1.TO.QM2) +
       CHLTYPE(SDR) +
       CONNAME('queue-uk-ibm-mq-qm-mq-uk.apps.itz-a2cjmp.infra01-lb.fra02.techzone.ibm.com(443)') +
       XMITQ(QM2.XMIT) +
       TRPTYPE(TCP) +
       CERTLABL(default) +
       SSLCIPH(TLS_AES_256_GCM_SHA384) +
       REPLACE
-----
** Setup receive channel in QM2 **
DEFINE CHANNEL(QM1.TO.QM2) +
       CHLTYPE(RCVR) +
       TRPTYPE(TCP) +
       SSLCIPH(TLS_AES_256_GCM_SHA384) +
       REPLACE
-----
** Create the destination queue on QM2 **
DEFINE QLOCAL(UK.TARGET.Q) REPLACE

** Create a transmission queue on QM1 **
DEFINE QLOCAL(QM2.XMIT) +
       USAGE(XMITQ) +
       REPLACE
** Create the remote queue definition on QM1 **
DEFINE QREMOTE(UK.REMOTE.Q) +
       RNAME(UK.TARGET.Q) +
       RQMNAME(QM2) +
       XMITQ(QM2.XMIT) +
       REPLACE
---------
QM1
│
├── UK.REMOTE.Q       ← application opens this
│       │
│       ├── RNAME  = UK.TARGET.Q
│       ├── RQMNAME = QM2
│       └── XMITQ = QM2.XMIT
│
└── QM2.XMIT           ← transmission queue
        │
        │ sender channel
        ▼
     QM2
        │
        ▼
   UK.TARGET.Q
----
** check remote queue ** 
DISPLAY QREMOTE(UK.REMOTE.Q) ALL

----
** check remote QM **
openssl s_client -connect queue-uk-ibm-mq-qm-mq-uk.apps.itz-a2cjmp.infra01-lb.fra02.techzone.ibm.com:443
----
## when running MQ in OCP, the OutboundSNI has to set to HOSTNAME, otherwise, the default is CHANNEL. 
----
** Remote queue test **

## Set the trigger queue
ALTER QLOCAL(QM2.XMIT) INITQ(SYSTEM.CHANNEL.INITQ)

## Create process objects
DEFINE PROCESS(QM2.TO.REMOTE) +
  APPLICID(RUNMQCHL) +
  ENVRDATA('CHLTYPE(SDR)')

## verify
DISPLAY CHINIT
