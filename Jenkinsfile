pipeline {
    agent any

    environment {
        AWS_REGION        = 'ap-south-1'
        DEV_DIR           = 'environments/dev'
        PLAN_FILE         = 'tfplan.binary'
        PLAN_JSON         = 'tfplan.json'
        REPORT_FILE       = 'compliance_report.md'
        S3_REPORT_BUCKET  = '' // Dynamically populated during pipeline run
    }

    stages {
        stage('Checkout Code') {
            steps {
                echo 'Checking out source repository...'
            }
        }

        stage('Terraform Init & Validate') {
            steps {
                dir("${env.DEV_DIR}") {
                    sh 'terraform init'
                    sh 'terraform fmt -check || true'
                    sh 'terraform validate'
                }
            }
        }

        stage('Drift Detection (Terraform Plan)') {
            steps {
                dir("${env.DEV_DIR}") {
                    // -detailed-exitcode returns 0 on no changes, 2 on drift detected, 1 on error
                    sh '''
                        set +e
                        terraform plan -detailed-exitcode -out=${PLAN_FILE}
                        EXIT_CODE=$?
                        echo $EXIT_CODE > exit_code.txt
                        if [ $EXIT_CODE -eq 1 ]; then
                            echo "Terraform plan failed!"
                            exit 1
                        fi
                    '''
                    // Convert binary plan to JSON format for evaluation
                    sh "terraform show -json ${env.PLAN_FILE} > ${env.PLAN_JSON}"
                }
            }
        }

       stage('Classify Drift & Generate Report') {
            steps {
                script {
                    sh "python3 scripts/classify_drift.py ${env.DEV_DIR}/${env.PLAN_JSON} ${env.REPORT_FILE}"
                    sh "cat ${env.REPORT_FILE}" // Fixed: Wrapped 'cat' inside sh step
                }
            }
        }

       stage('Upload Compliance Report to S3') {
            steps {
                dir("${env.DEV_DIR}") {
                    script {
                        // 1. Try fetching bucket name from terraform output
                        def bucket = sh(script: "terraform output -raw s3_report_bucket 2>/dev/null || echo ''", returnStdout: true).trim()
                        
                        // 2. Fallback: Search across all AWS regions for the bucket
                        if (bucket == "null" || bucket == "" || bucket == "None") {
                            bucket = sh(script: "aws s3api list-buckets --query 'Buckets[?contains(Name, `dev-drift-reports`)].Name | [0]' --output text", returnStdout: true).trim()
                        }

                        if (bucket != "None" && bucket != "null" && bucket != "") {
                            env.S3_REPORT_BUCKET = bucket
                            echo "Found S3 Bucket: ${env.S3_REPORT_BUCKET}"
                            
                            // 3. Force upload using region us-east-1 where the bucket resides
                            sh "aws s3 cp ../../${env.REPORT_FILE} s3://${env.S3_REPORT_BUCKET}/reports/compliance_report_\$(date +%Y%m%d_%H%M%S).md --region us-east-1"
                            echo "Successfully uploaded compliance report to s3://${env.S3_REPORT_BUCKET}/reports/"
                        } else {
                            echo "[NOTICE] S3 Report bucket not found. Skipping S3 upload step."
                        }
                    }
                }
            }
        }

        stage('Approval Gate for Remediation') {
            steps {
                script {
                    def exitCode = readFile("${env.DEV_DIR}/exit_code.txt").trim()
                    if (exitCode == "2") {
                        input message: 'Drift detected! Do you want to apply Terraform to remediate and bring AWS back in sync?', ok: 'Remediate Drift'
                    } else {
                        echo 'No drift detected. Skipping remediation step.'
                    }
                }
            }
        }

        stage('Apply Remediation') {
            steps {
                dir("${env.DEV_DIR}") {
                    script {
                        def exitCode = readFile("${env.DEV_DIR}/exit_code.txt").trim()
                        if (exitCode == "2") {
                            sh "terraform apply -auto-approve ${env.PLAN_FILE}"
                            echo "Remediation successfully applied."
                        }
                    }
                }
            }
        }
    }

    post {
        always {
            cleanWs()
        }
    }
}
