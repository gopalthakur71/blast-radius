# A cost alarm for the lab only: it counts just the resources tagged Project = sre-lab.
# The tag comes from default_tags in infra/level0/versions.tf, so everything level0 builds is counted.
# budget.tf (sre-lab-monthly) is the safety net for the whole account; this one answers
# "how much did the lab itself cost this month?"
#
# Not counted: public IPv4 address charges (AWS can't tag them), and any spend from before
# the Project tag was activated for billing on 2026-11-18.

resource "aws_budgets_budget" "lab" {
  name         = "sre-lab-project"
  budget_type  = "COST"
  limit_amount = "5" # USD per month, for the lab only
  limit_unit   = "USD"
  time_unit    = "MONTHLY" # resets on the 1st of each month

  # Only count costs from resources tagged Project = sre-lab.
  # "user:" = a tag we made (not an AWS one); "$" separates the tag key from its value.
  # This only works because the Project tag was activated in Billing (cost allocation tags).
  cost_filter {
    name   = "TagKeyValue"
    values = ["user:Project$sre-lab"]
  }

  # Email when lab spend so far this month passes 50% of the limit ($2.50).
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 50
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_email]
  }

  # Email when AWS predicts the month will end above 100% of the limit ($5).
  # An early warning: it fires before the money is actually spent.
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_email]
  }
}
