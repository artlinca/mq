#!/bin/bash

# Script to toggle IBM MQ Queue Manager role between Live and Recovery
# Toggles both metadata.labels.role and spec.queueManager.availability.nativeHAGroups.local.role

QM_NAME="exampleqm"

# Colors for output
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

echo "=========================================="
echo "MQ Queue Manager Role Toggle Script"
echo "=========================================="
echo ""

# Check if oc is available
if ! command -v oc &> /dev/null; then
    echo -e "${RED}❌ Error: 'oc' command not found${NC}"
    echo "Please install OpenShift CLI or ensure it's in your PATH"
    exit 1
fi

# Check if logged in to OpenShift
if ! oc whoami &> /dev/null; then
    echo -e "${RED}❌ Error: Not logged in to OpenShift${NC}"
    echo "Please run: oc login"
    exit 1
fi

echo -e "${BLUE}📋 Getting current Queue Manager configuration...${NC}"
echo ""

# Get current role from metadata.labels.role
CURRENT_LABEL_ROLE=$(oc get queuemanager $QM_NAME -o jsonpath='{.metadata.labels.role}' 2>/dev/null)

# Get current role from spec.queueManager.availability.nativeHAGroups.local.role
CURRENT_SPEC_ROLE=$(oc get queuemanager $QM_NAME -o jsonpath='{.spec.queueManager.availability.nativeHAGroups.local.role}' 2>/dev/null)

if [ -z "$CURRENT_LABEL_ROLE" ] && [ -z "$CURRENT_SPEC_ROLE" ]; then
    echo -e "${RED}❌ Error: Could not find Queue Manager '$QM_NAME'${NC}"
    echo ""
    echo "Available Queue Managers:"
    oc get queuemanager
    exit 1
fi

echo -e "${BLUE}Current Configuration:${NC}"
echo "  metadata.labels.role: ${YELLOW}$CURRENT_LABEL_ROLE${NC}"
echo "  spec.queueManager.availability.nativeHAGroups.local.role: ${YELLOW}$CURRENT_SPEC_ROLE${NC}"
echo ""

# Determine new role (toggle)
if [ "$CURRENT_LABEL_ROLE" == "Live" ] || [ "$CURRENT_SPEC_ROLE" == "Live" ]; then
    NEW_ROLE="Recovery"
    echo -e "${YELLOW}🔄 Switching from Live to Recovery...${NC}"
elif [ "$CURRENT_LABEL_ROLE" == "Recovery" ] || [ "$CURRENT_SPEC_ROLE" == "Recovery" ]; then
    NEW_ROLE="Live"
    echo -e "${YELLOW}🔄 Switching from Recovery to Live...${NC}"
else
    echo -e "${RED}❌ Error: Current role is neither 'Live' nor 'Recovery'${NC}"
    echo "Current values: label='$CURRENT_LABEL_ROLE', spec='$CURRENT_SPEC_ROLE'"
    exit 1
fi

echo ""
read -p "Do you want to proceed with the role change? (y/n): " -n 1 -r
echo ""
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Operation cancelled."
    exit 0
fi

echo ""
echo -e "${BLUE}📝 Applying changes...${NC}"
echo ""

# Using oc patch (recommended - atomic operation)
echo "Using 'oc patch' command..."
oc patch queuemanager $QM_NAME --type='json' -p="[
  {\"op\": \"replace\", \"path\": \"/metadata/labels/role\", \"value\": \"$NEW_ROLE\"},
  {\"op\": \"replace\", \"path\": \"/spec/queueManager/availability/nativeHAGroups/local/role\", \"value\": \"$NEW_ROLE\"}
]"

if [ $? -eq 0 ]; then
    echo ""
    echo -e "${GREEN}✅ Successfully changed role to: $NEW_ROLE${NC}"
    echo ""
    
    # Verify the change
    echo -e "${BLUE}📋 Verifying changes...${NC}"
    sleep 2
    
    NEW_LABEL_ROLE=$(oc get queuemanager $QM_NAME -o jsonpath='{.metadata.labels.role}')
    NEW_SPEC_ROLE=$(oc get queuemanager $QM_NAME -o jsonpath='{.spec.queueManager.availability.nativeHAGroups.local.role}')
    
    echo ""
    echo -e "${BLUE}New Configuration:${NC}"
    echo "  metadata.labels.role: ${GREEN}$NEW_LABEL_ROLE${NC}"
    echo "  spec.queueManager.availability.nativeHAGroups.local.role: ${GREEN}$NEW_SPEC_ROLE${NC}"
    echo ""
    
    if [ "$NEW_LABEL_ROLE" == "$NEW_ROLE" ] && [ "$NEW_SPEC_ROLE" == "$NEW_ROLE" ]; then
        echo -e "${GREEN}✅ Verification successful! Both roles updated correctly.${NC}"
    else
        echo -e "${YELLOW}⚠️  Warning: Roles may not have updated correctly${NC}"
        echo "Expected: $NEW_ROLE"
        echo "Got: label='$NEW_LABEL_ROLE', spec='$NEW_SPEC_ROLE'"
    fi
else
    echo ""
    echo -e "${RED}❌ Failed to update Queue Manager role${NC}"
    exit 1
fi

echo ""
echo "=========================================="
echo -e "${GREEN}✅ Role toggle completed!${NC}"
echo "=========================================="
echo ""
echo "Useful commands:"
echo "-------------------------------------------"
echo "View Queue Manager status:"
echo "  oc get queuemanager $QM_NAME"
echo ""
echo "View full YAML:"
echo "  oc get queuemanager $QM_NAME -o yaml"
echo ""
echo "View just the roles:"
echo "  oc get queuemanager $QM_NAME -o jsonpath='{.metadata.labels.role}' && echo"
echo "  oc get queuemanager $QM_NAME -o jsonpath='{.spec.queueManager.availability.nativeHAGroups.local.role}' && echo"
echo ""
echo "Watch Queue Manager pods:"
echo "  oc get pods -l app.kubernetes.io/name=ibm-mq"
echo "=========================================="

# Made with Bob
