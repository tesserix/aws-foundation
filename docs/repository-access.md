# Repository access and merge gates

`aws-foundation` is public. Anyone may read, clone and fork it. Repository write
access is limited to the existing administrators `Sam123ben` (Samyak Rout) and
`mahesh-sangawar` (Mahesh Sangawar). GitHub authorizes accounts, not Git commit
email addresses. Organization owners retain GitHub's administrative authority.

Active branch and tag rulesets restrict ref creation, updates and deletion to
repository administrators. `main` additionally requires a pull request, one code
owner approval from the other approved account, approval after the latest push,
resolved conversations, an up-to-date branch and the GitHub Actions check
`Development runtime IAM gate`. Stale approvals are dismissed. Administrators
must follow these merge gates. Force pushes and deletion of `main` are disabled;
only squash merging is enabled.

The IAM gate runs on every pull request targeting `main` and every push to
`main`, avoiding a permanently pending required check on unrelated paths. It
checks Terraform formatting, validation and the runtime IAM safety tests without
AWS credentials. Code owners cover every tracked path, including workflow and
ownership changes. The default Actions token is read-only and cannot approve
pull requests.

GitHub's collaborator-only interaction restriction prevents outside accounts
from opening issues or pull requests while active. GitHub limits this setting
to six months: it was enabled on 16 December 2026 and must be renewed before its
API-reported expiry. Its expiry does not grant push or merge access. Existing
public clones and forks cannot be revoked by repository settings.

These repository settings do not stop AWS foundation or deploy to production.
Development sleep remains limited to Mark8ly, Roamie, Helivanta and Home Chef;
co-parenting, the blog and shared foundation services remain excluded. Resources
are stopped and restored, not deleted.
