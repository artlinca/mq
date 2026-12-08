#!/bin/bash

# Script to put messages to MQ queue and verify with count and data display

QM_NAME="EXAMPLEQM"
QUEUE_NAME="UK.ORDER.RQ"
BASE_URL="https://exampleqm-ibm-mq-web-mq-us.apps.itz-0ue01x.infra01-lb.wdc07.techzone.ibm.com"
USERNAME="mqadmin"
PASSWORD="mqadmin"

# Colors for output
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

echo "==============================================="
echo "MQ Message Put and Verify Script -- UK.ORDER.RQ"
echo "==============================================="
echo ""

# Function to get queue depth
get_queue_depth() {
    local depth=$(curl -s -k -X GET \
        "$BASE_URL/ibmmq/rest/v3/admin/qmgr/$QM_NAME/queue/$QUEUE_NAME" \
        -H 'ibm-mq-rest-csrf-token: blank' \
        -u "$USERNAME:$PASSWORD" | grep -o '"currentDepth":[0-9]*' | cut -d':' -f2)
    echo "$depth"
}

# Function to browse messages (non-destructive)
browse_messages() {
    local count=$1
    echo -e "${BLUE}📋 Browsing messages on queue (non-destructive):${NC}"
    echo "-------------------------------------------"
    
    for ((i=1; i<=count; i++)); do
        echo -e "${YELLOW}Message #$i:${NC}"
        curl -s -k -X GET \
            "$BASE_URL/ibmmq/rest/v2/messaging/qmgr/$QM_NAME/queue/$QUEUE_NAME/message" \
            -H 'ibm-mq-rest-csrf-token: blank' \
            -u "$USERNAME:$PASSWORD" \
            -H 'ibm-mq-rest-gateway-browse: true'
        echo ""
        echo "-------------------------------------------"
    done
}

# Get initial queue depth
echo -e "${BLUE}📊 Initial Queue Depth:${NC}"
INITIAL_DEPTH=$(get_queue_depth)
echo -e "Current messages in queue: ${GREEN}$INITIAL_DEPTH${NC}"
echo ""

# Ask how many messages to send
read -p "How many messages do you want to send? (default: 1): " NUM_MESSAGES
NUM_MESSAGES=${NUM_MESSAGES:-1}

# Ask for persistence
echo ""
echo "Message persistence options:"
echo "  1) Persistent (survives restart)"
echo "  2) Non-persistent (faster, lost on restart)"
read -p "Choose persistence (1 or 2, default: 1): " PERSIST_CHOICE
PERSIST_CHOICE=${PERSIST_CHOICE:-1}

if [ "$PERSIST_CHOICE" == "1" ]; then
    PERSISTENCE_HEADER="-H 'ibm-mq-md-persistence: persistent'"
    PERSIST_TYPE="PERSISTENT"
else
    PERSISTENCE_HEADER="-H 'ibm-mq-md-persistence: nonPersistent'"
    PERSIST_TYPE="NON-PERSISTENT"
fi

echo ""
echo "=========================================="
echo -e "${GREEN}Sending $NUM_MESSAGES $PERSIST_TYPE message(s)...${NC}"
echo "=========================================="
echo ""

# Send messages
SUCCESS_COUNT=0
for ((i=1; i<=NUM_MESSAGES; i++)); do
    TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')
    MESSAGE="Test message #$i - $TIMESTAMP"
    
    echo -e "${BLUE}Sending message $i/$NUM_MESSAGES...${NC}"
    
    RESPONSE=$(curl -s -w "\n%{http_code}" -k -X POST \
        "$BASE_URL/ibmmq/rest/v2/messaging/qmgr/$QM_NAME/queue/$QUEUE_NAME/message" \
        -H 'Content-Type: text/plain' \
        -H 'ibm-mq-rest-csrf-token: blank' \
        -H "ibm-mq-md-persistence: $([ "$PERSIST_CHOICE" == "1" ] && echo "persistent" || echo "nonPersistent")" \
        -u "$USERNAME:$PASSWORD" \
        -d "$MESSAGE")
    
    HTTP_CODE=$(echo "$RESPONSE" | tail -n1)
    
    if [ "$HTTP_CODE" == "201" ]; then
        echo -e "${GREEN}✅ Message $i sent successfully${NC}"
        echo -e "   Content: ${YELLOW}$MESSAGE${NC}"
        SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
    else
        echo -e "${RED}❌ Failed to send message $i (HTTP $HTTP_CODE)${NC}"
    fi
    echo ""
done

echo "=========================================="
echo -e "${GREEN}Summary:${NC}"
echo "=========================================="
echo -e "Messages sent successfully: ${GREEN}$SUCCESS_COUNT/$NUM_MESSAGES${NC}"
echo ""

# Get final queue depth
echo -e "${BLUE}📊 Final Queue Depth:${NC}"
FINAL_DEPTH=$(get_queue_depth)
echo -e "Current messages in queue: ${GREEN}$FINAL_DEPTH${NC}"
echo -e "Messages added: ${GREEN}$((FINAL_DEPTH - INITIAL_DEPTH))${NC}"
echo ""

# Ask if user wants to browse messages
if [ "$FINAL_DEPTH" -gt 0 ]; then
    read -p "Do you want to browse the messages in the queue? (y/n): " -n 1 -r
    echo ""
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        echo ""
        browse_messages $FINAL_DEPTH
    fi
fi

echo ""
echo "=========================================="
echo -e "${GREEN}✅ Script completed!${NC}"
echo "=========================================="
echo ""
echo "Quick commands:"
echo "-------------------------------------------"
echo "Get queue depth:"
echo "  curl -s -k '$BASE_URL/ibmmq/rest/v3/admin/qmgr/$QM_NAME/queue/$QUEUE_NAME' -H 'ibm-mq-rest-csrf-token: blank' -u '$USERNAME:$PASSWORD' | grep currentDepth"
echo ""
echo "Browse message (non-destructive):"
echo "  curl -k '$BASE_URL/ibmmq/rest/v2/messaging/qmgr/$QM_NAME/queue/$QUEUE_NAME/message' -H 'ibm-mq-rest-csrf-token: blank' -H 'ibm-mq-rest-gateway-browse: true' -u '$USERNAME:$PASSWORD'"
echo ""
echo "Get message (destructive - removes from queue):"
echo "  curl -k -X DELETE '$BASE_URL/ibmmq/rest/v2/messaging/qmgr/$QM_NAME/queue/$QUEUE_NAME/message' -H 'ibm-mq-rest-csrf-token: blank' -u '$USERNAME:$PASSWORD'"
echo "=========================================="

