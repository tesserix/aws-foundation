resource "aws_iam_role" "deploy" {
  name = "fe3dr-dev-deploy"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::329930151578:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_Admin_8ab69c5dd7d925bd" }
        Action    = "sts:AssumeRole"
      },
      {
        Effect    = "Allow"
        Principal = { Federated = "arn:aws:iam::737498657979:oidc-provider/token.actions.githubusercontent.com" }
        Action    = "sts:AssumeRoleWithWebIdentity"
        Condition = { StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:tesserix/Home-Chef-App:environment:development"
        } }
      }
    ]
  })
  tags = { product = "fe3dr" }
}

resource "aws_iam_role_policy" "deploy" {
  name = "publish-and-update-development"
  role = aws_iam_role.deploy.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
      {
        Effect   = "Allow"
        Action   = ["ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:DescribeImages", "ecr:DescribeRepositories", "ecr:BatchGetImage"]
        Resource = "arn:aws:ecr:ap-south-1:737498657979:repository/homechef-development/*"
      },
      {
        Effect   = "Allow"
        Action   = ["ecs:DescribeServices", "ecs:UpdateService"]
        Resource = "arn:aws:ecs:ap-south-1:737498657979:service/homechef-development/homechef-development"
      }
    ]
  })
}
