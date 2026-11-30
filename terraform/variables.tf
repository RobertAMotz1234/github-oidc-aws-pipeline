 variable "aws_region" {
  description = "AWS Region for all resources."
  type        = string
  default     = "us-east-2"
}

variable "github_owner" {
  description = "GitHub user or organization that owns the repo."
  type        = string
  default     = "RobertAMotz1234"
}

variable "github_repo" {
  description = "Repository allowed to assume the deploy role."
  type        = string
  default     = "github-oidc-aws-pipeline"
}

variable "allowed_branch" {
  description = "Only workflows running on this branch can deploy."
  type        = string
  default     = "main"
}

variable "github_owner_id" {
  description = "Numeric ID of the GitHub owner (used in GitHub's immutable OIDC subject)."
  type        = string
  default     = "246022139"
}

variable "github_repo_id" {
  description = "Numeric ID of the GitHub repo (used in GitHub's immutable OIDC subject)."
  type        = string
  default     = "1477057968"
}