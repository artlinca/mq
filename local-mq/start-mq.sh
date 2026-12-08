podman machine start
podman run --platform linux/amd64 --env LICENSE=accept --env MQ_QMGR_NAME=QM1 --publish 1414:1414 --publish 9443:9443 --detach --name mq icr.io/ibm-messaging/mq:latest
