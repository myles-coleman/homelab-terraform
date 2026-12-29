# Scoped read-only identity for the SigNoz cost exporter CronJob in
# homelab-cluster. Cost Explorer is an account-level API, so ce:GetCostAndUsage
# has no resource ARN to narrow; the policy grants that single action and the
# exporter does nothing but read daily UnblendedCost.

data "aws_iam_policy_document" "aws_cost_read" {
  statement {
    sid       = "ReadCostAndUsage"
    effect    = "Allow"
    actions   = ["ce:GetCostAndUsage"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "aws_cost_read" {
  name        = "${var.cluster_name}-aws-cost-read-policy"
  description = "Read-only Cost Explorer access for the homelab cost exporter"
  policy      = data.aws_iam_policy_document.aws_cost_read.json
}

resource "aws_iam_user" "aws_cost_exporter" {
  name = "${var.cluster_name}-aws-cost-exporter"

  tags = {
    Name    = "Cost exporter for the SigNoz Costs dashboard"
    Purpose = "cost-tracking"
  }
}

resource "aws_iam_user_policy_attachment" "aws_cost_exporter" {
  user       = aws_iam_user.aws_cost_exporter.name
  policy_arn = aws_iam_policy.aws_cost_read.arn
}

resource "aws_iam_access_key" "aws_cost_exporter" {
  user = aws_iam_user.aws_cost_exporter.name
}
