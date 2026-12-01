#!/usr/bin/env bash
# Bootstraps or hardens a GCP project with required APIs only, an optional 50/90/100%
# monthly budget guard, a least-privilege VM service account, and IAP-only SSH ingress.
set -euo pipefail

export CLOUDSDK_CORE_DISABLE_PROMPTS=1

PROJECT_ID="${PROJECT_ID:?Set PROJECT_ID (e.g. my-ios-lab-1234)}"
BILLING_ACCOUNT_ID="${BILLING_ACCOUNT_ID:-}"
CREATE_PROJECT="${CREATE_PROJECT:-auto}" # auto | true | false
BUDGET_AMOUNT="${BUDGET_AMOUNT:-100}"
BUDGET_CURRENCY="${BUDGET_CURRENCY:-USD}"
SERVICE_ACCOUNT_NAME="${SERVICE_ACCOUNT_NAME:-ios-linux-lab-sa}"
SA_EMAIL="${SERVICE_ACCOUNT_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
NETWORK_NAME="${NETWORK_NAME:-default}"

project_exists=false
if gcloud projects describe "$PROJECT_ID" >/dev/null 2>&1; then
    project_exists=true
fi

if [[ "$CREATE_PROJECT" == "true" ]] || { [[ "$CREATE_PROJECT" == "auto" ]] && [[ "$project_exists" == "false" ]]; }; then
    echo "=== Creating project ${PROJECT_ID} ==="
    gcloud projects create "$PROJECT_ID" --name="$PROJECT_ID" --quiet
fi

if [[ -n "$BILLING_ACCOUNT_ID" ]]; then
    echo "=== Linking billing account and creating ${BUDGET_AMOUNT} ${BUDGET_CURRENCY} budget guard ==="
    gcloud billing projects link "$PROJECT_ID" --billing-account="$BILLING_ACCOUNT_ID" --quiet
    gcloud services enable compute.googleapis.com billingbudgets.googleapis.com --project="$PROJECT_ID" --quiet
    PROJECT_NUMBER="$(gcloud projects describe "$PROJECT_ID" --format="value(projectNumber)")"
    gcloud billing budgets create \
        --billing-account="$BILLING_ACCOUNT_ID" \
        --billing-project="$PROJECT_ID" \
        --display-name="${PROJECT_ID}-budget-guard" \
        --budget-amount="${BUDGET_AMOUNT}${BUDGET_CURRENCY}" \
        --filter-projects="projects/${PROJECT_NUMBER}" \
        --threshold-rule=percent=0.5 \
        --threshold-rule=percent=0.9 \
        --threshold-rule=percent=1.0 \
        --quiet || echo "Note: budget may already exist or require billing admin permissions; verify in Cloud Console."
else
    echo "=== Enabling Compute Engine API (BILLING_ACCOUNT_ID unset; skipping billing link/budget) ==="
    gcloud services enable compute.googleapis.com --project="$PROJECT_ID" --quiet
fi

echo "=== Ensuring least-privilege VM service account ${SA_EMAIL} ==="
if ! gcloud iam service-accounts describe "$SA_EMAIL" --project="$PROJECT_ID" >/dev/null 2>&1; then
    gcloud iam service-accounts create "$SERVICE_ACCOUNT_NAME" \
        --project="$PROJECT_ID" \
        --display-name="Minimal SA for iOS Linux lab VM" \
        --quiet
fi

for ROLE in roles/logging.logWriter roles/monitoring.metricWriter; do
    gcloud projects add-iam-policy-binding "$PROJECT_ID" \
        --member="serviceAccount:${SA_EMAIL}" \
        --role="$ROLE" \
        --quiet >/dev/null
done

echo "=== Hardening VPC firewall (${NETWORK_NAME}): removing public ingress, enabling IAP-only SSH ==="
for RULE in default-allow-ssh default-allow-icmp default-allow-rdp; do
    if gcloud compute firewall-rules describe "$RULE" --project="$PROJECT_ID" >/dev/null 2>&1; then
        gcloud compute firewall-rules delete "$RULE" --project="$PROJECT_ID" --quiet
    fi
done

if ! gcloud compute firewall-rules describe allow-ssh-iap --project="$PROJECT_ID" >/dev/null 2>&1; then
    gcloud compute firewall-rules create allow-ssh-iap \
        --project="$PROJECT_ID" \
        --network="$NETWORK_NAME" \
        --direction=INGRESS \
        --action=ALLOW \
        --rules=tcp:22 \
        --source-ranges=35.235.240.0/20 \
        --description="Allow SSH strictly via Cloud Identity-Aware Proxy" \
        --quiet
fi

echo "Project ${PROJECT_ID} is ready (SA: ${SA_EMAIL}, firewall: allow-ssh-iap)."
