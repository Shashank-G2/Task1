# Tell Terraform to use AWS provider
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Use your AWS profile
provider "aws" {
  region  = "ap-south-1"
  profile = "deepdusttaskone"
}

# ── DynamoDB Table ──────────────────────────────────────────
resource "aws_dynamodb_table" "sorting_logs" {
  name         = "SortingAPILogs"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  tags = {
    Name = "SortingAPILogs"
  }
}

# ── IAM Role for Lambda ─────────────────────────────────────
resource "aws_iam_role" "lambda_role" {
  name = "LambdaSortingRole-tf"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

# Attach DynamoDB permissions to the role
resource "aws_iam_role_policy_attachment" "dynamodb" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonDynamoDBFullAccess"
}

# Attach CloudWatch logs permissions
resource "aws_iam_role_policy_attachment" "lambda_basic" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# ── Lambda Function ─────────────────────────────────────────
resource "aws_lambda_function" "sorting_fn" {
  filename         = "lambda_function.zip"
  function_name    = "SortingAPIFunction-tf"
  role             = aws_iam_role.lambda_role.arn
  handler          = "lambda_function.lambda_handler"
  runtime          = "python3.12"
  source_code_hash = filebase64sha256("lambda_function.zip")

  depends_on = [
    aws_iam_role_policy_attachment.dynamodb,
    aws_iam_role_policy_attachment.lambda_basic
  ]
}

# ── API Gateway ─────────────────────────────────────────────
resource "aws_apigatewayv2_api" "sorting_api" {
  name          = "SortingAPI-tf"
  protocol_type = "HTTP"
}

# Integration between API Gateway and Lambda
resource "aws_apigatewayv2_integration" "lambda_integration" {
  api_id             = aws_apigatewayv2_api.sorting_api.id
  integration_type   = "AWS_PROXY"
  integration_uri    = aws_lambda_function.sorting_fn.invoke_arn
  payload_format_version = "2.0"
}

# Define POST /sort route
resource "aws_apigatewayv2_route" "sort_route" {
  api_id    = aws_apigatewayv2_api.sorting_api.id
  route_key = "POST /sort"
  target    = "integrations/${aws_apigatewayv2_integration.lambda_integration.id}"
}

# Auto-deploy stage
resource "aws_apigatewayv2_stage" "default_stage" {
  api_id      = aws_apigatewayv2_api.sorting_api.id
  name        = "$default"
  auto_deploy = true
}

# Permission for API Gateway to invoke Lambda
resource "aws_lambda_permission" "apigw" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.sorting_fn.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.sorting_api.execution_arn}/*/*"
}
