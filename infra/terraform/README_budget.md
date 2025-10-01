Budget setup (Terraform)

1) Find your billing account ID (format ########-######-######):
   - Console: Billing > Account management
   - Or: gcloud beta billing accounts list

2) Configure variables in terraform.tfvars:

   project_id           = "tennie-projectecho-demo"
   enable_budget        = true
   billing_account_id   = "123456-ABCDEF-123456"   # your billing account
   budget_amount        = 300                       # monthly amount
   budget_currency_code = "AUD"                    # must match billing account currency
   budget_thresholds    = [0.5, 0.9, 1.0]          # notify at 50%, 90%, 100%

   # Optional: send alerts via Cloud Monitoring notification channels
   # If omitted or left empty, Google will notify default Billing Admin recipients.
   budget_email_recipients = [
     "owner@example.com",
     "finops@example.com"
   ]

3) Apply:
   - terraform init
   - terraform apply

Notes
- Currency must match your billing account. Example: AUD for Australian billing accounts.
- If budget_email_recipients is empty, alerts go to Billing Admins by default. When provided, alerts also route via Monitoring email channels defined by Terraform.
- Keep GPU cost guardrails: gpu_max_nodes=1 and enable_gpu=false by default; enable only for tests.
- Consider preemptible GPU nodes for batch workloads that tolerate interruption.
