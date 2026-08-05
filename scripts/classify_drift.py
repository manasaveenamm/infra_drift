import json
import sys
import os

def classify_drift(plan_json_path, report_output_path):
    if not os.path.exists(plan_json_path):
        print(f"Error: Plan file {plan_json_path} not found.")
        sys.exit(1)

    with open(plan_json_path, 'r') as f:
        plan_data = json.load(f)

    resource_changes = plan_data.get('resource_changes', [])
    drift_summary = {
        "INFORMATIONAL": [],
        "MEDIUM": [],
        "HIGH": [],
        "DESTRUCTIVE": []
    }

    for change in resource_changes:
        actions = change.get('change', {}).get('actions', [])
        resource_type = change.get('type')
        resource_name = change.get('name')
        address = change.get('address')

        # Ignore no-op resources
        if actions == ['no-op']:
            continue

        # 1. DESTRUCTIVE: Resource replacement or deletion
        if 'delete' in actions:
            drift_summary["DESTRUCTIVE"].append({
                "address": address,
                "reason": "Resource is scheduled for DELETION or REPLACEMENT."
            })
            continue

        # 2. HIGH RISK: Security Group open to public or S3 public access changes
        if resource_type == "aws_security_group":
            drift_summary["HIGH"].append({
                "address": address,
                "reason": "Security group ingress/egress rules modified (Risk of open ports)."
            })
        elif resource_type == "aws_s3_bucket_public_access_block":
            drift_summary["HIGH"].append({
                "address": address,
                "reason": "S3 Public Access Configuration altered."
            })
        # 3. MEDIUM RISK: EC2 instance attributes or IAM role changes
        elif resource_type in ["aws_instance", "aws_iam_role", "aws_iam_instance_profile"]:
            drift_summary["MEDIUM"].append({
                "address": address,
                "reason": "Core compute or identity resource modified."
            })
        # 4. INFORMATIONAL: Tags, routes, or networking additions
        else:
            drift_summary["INFORMATIONAL"].append({
                "address": address,
                "reason": "Non-critical configuration or metadata drift detected."
            })

    # Generate Markdown Compliance Report
    report_content = f"# Infrastructure Drift & Compliance Report\n\n"
    report_content += f"**Total Drifted Resources:** {sum(len(v) for v in drift_summary.values())}\n\n"

    for severity, items in drift_summary.items():
        report_content += f"## Severity: {severity} ({len(items)})\n"
        if not items:
            report_content += "_No items in this category._\n\n"
        else:
            for item in items:
                report_content += f"- **Resource:** `{item['address']}`\n  - **Details:** {item['reason']}\n"
            report_content += "\n"

    with open(report_output_path, 'w') as f:
        f.write(report_content)

    print(f"[SUCCESS] Compliance report generated at {report_output_path}")

if __name__ == "__main__":
    if len(sys.argv) < 3:
        print("Usage: python classify_drift.py <plan_json_path> <report_output_path>")
        sys.exit(1)
    
    classify_drift(sys.argv[1], sys.argv[2])