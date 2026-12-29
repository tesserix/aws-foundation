# The OIDC provider is owned by accounts. Keep this role separate from github-deploy.
resource "aws_iam_role" "roamie_deploy" {
  name = "roamie-production-deploy"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = "arn:aws:iam::${local.prod_account_id}:oidc-provider/token.actions.githubusercontent.com" }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = { StringEquals = {
        "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
        "token.actions.githubusercontent.com:sub" = [
          # Same repository (id 1387237581) before and after its rename to kora.
          "repo:tesserix@263674381/roamie@1387237581:environment:production",
          "repo:tesserix@263674381/kora@1387237581:environment:production",
        ]
      } }
    }]
  })
  tags = { product = "roamie" }
}

resource "aws_iam_role_policy" "roamie_deploy" {
  name = "publish-and-update-api"
  role = aws_iam_role.roamie_deploy.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:DescribeImages", "ecr:DescribeRepositories"]
        Resource = "arn:aws:ecr:ap-south-1:${local.prod_account_id}:repository/roamie-production-api"
      },
      {
        Effect   = "Allow"
        Action   = ["lambda:GetFunctionConfiguration", "lambda:UpdateFunctionCode"]
        Resource = "arn:aws:lambda:ap-south-1:${local.prod_account_id}:function:roamie-production-api"
      }
    ]
  })
}
