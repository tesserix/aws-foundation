# Development data retention

These AWS CLI lifecycle configurations belong to account 737498657979 in ap-south-1. Read the existing configuration before any update. The S3 file maps bucket names to complete put-bucket-lifecycle-configuration inputs. Preserve any unrelated rules.

Mark8ly uploads and temporary deployment records expire after three days. In versioned buckets S3 first adds a delete marker. Superseded media versions expire after one more day. Expiration runs asynchronously. Preserve current deployed assets, active state, co-parenting files and the shared database's seven-day recovery window.

Apply a three-day CloudWatch retention limit to Mark8ly application groups in Mumbai and Virginia unless a shorter limit already applies. Keep account security audit logs separate. Preview the sst-asset ECR policy and check running and rollback task definitions for untagged digest references before changing it.

HomeChef and Roamie dev have retired. Keep empty public zones until the parent Cloudflare delegations have been removed and the previous NS TTL has elapsed. Do not apply a plan that replaces the shared database or changes other products.
