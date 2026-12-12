"""GitHub delivery configuration and saved-plan integrity checks; no credentials."""
import hashlib
import json
import os
from pathlib import Path
import re
import sys

STACKS = {
    'bootstrap': 'shared/agentgateway/bootstrap',
    'organization': 'org',
    'gcp': 'shared/agentgateway/gcp',
    'certificate': 'shared/agentgateway/dns',
    'gateway': 'shared/agentgateway',
    'dns-cutover': 'shared/agentgateway/dns',
}


class ConfigurationError(ValueError):
    pass


def authorize(stack, sha, approval):
    if stack not in STACKS or not re.fullmatch(r'[a-f0-9]{40}', sha) or approval != f'{stack} {sha}':
        raise ValueError('Apply requires the exact authorization: <stack> <source commit SHA>')


def configuration(stack, ref, configs, roles):
    if stack not in STACKS or ref != 'refs/heads/main':
        raise ValueError('Delivery is restricted to a named stack on main')
    account = '329930151578' if stack == 'organization' else '838547582458'
    try:
        config = json.loads(configs)[stack]
    except (KeyError, TypeError, json.JSONDecodeError):
        raise ConfigurationError(f'Configure repository variable AGENTGATEWAY_CONFIG with a {stack} variables object. See docs/operations/agentgateway-workflow-delivery.md.') from None
    try:
        role = json.loads(roles)[stack]
    except (KeyError, TypeError, json.JSONDecodeError):
        raise ConfigurationError(f'Configure environment variable AGENTGATEWAY_ROLES with an existing {stack} CI role in account {account}. An authorized foundation administrator must first provision its GitHub OIDC trust and state access; the workflow cannot bootstrap its own identity.') from None
    if not isinstance(config, dict) or not isinstance(role, str) or not re.fullmatch(rf'arn:aws:iam::{account}:role/[A-Za-z0-9+=,.@_/-]+', role):
        raise ValueError('Configuration must contain a variables object and a role in the exact target account')
    config = dict(config)
    if stack == 'bootstrap':
        config['deployment_auth_mode'] = 'member'
    if stack in ('certificate', 'gateway', 'dns-cutover'):
        config['deployment_auth_mode'] = 'direct'
    if stack in ('certificate', 'dns-cutover'):
        config['enable_cutover'] = stack == 'dns-cutover'
    return config, role


def summarize(plan):
    lines = ['## Terraform resource actions', '', 'Values are omitted. Review the confidential saved plan before approving production.', '']
    for resource in plan.get('resource_changes', []):
        actions = resource['change']['actions']
        if actions != ['no-op']:
            address = resource['address'].replace('`', '').replace('\n', '')
            lines.append(f"- `{address}`: {' → '.join(actions)}")
    return '\n'.join(lines) + '\n'


def hashes(root):
    return {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted(root.rglob('*')) if p.is_file() and p.name != 'manifest.json'}


def seal(root, stack, sha, run):
    (root / 'manifest.json').write_text(json.dumps({'stack': stack, 'sha': sha, 'run': run, 'files': hashes(root)}))


def verify(root, stack, sha, run):
    manifest = json.loads((root / 'manifest.json').read_text())
    expected = {'stack': stack, 'sha': sha, 'run': run, 'files': hashes(root)}
    if manifest != expected or 'plan.tfplan' not in manifest['files']:
        raise ValueError('Saved plan identity or file digest mismatch; generate a new plan')


def protected_environment(environment, branches):
    rules = environment.get('protection_rules', [])
    if not any(rule.get('type') == 'required_reviewers' and rule.get('reviewers') for rule in rules):
        raise ValueError('Production requires a reviewer protection rule supported by the GitHub plan')
    if not environment.get('deployment_branch_policy', {}).get('custom_branch_policies'):
        raise ValueError('Production requires explicit main-only deployment policy')
    policies = branches.get('branch_policies', [])
    if len(policies) != 1 or policies[0].get('name') != 'main' or policies[0].get('type') != 'branch':
        raise ValueError('Production deployments must be restricted to the main branch')


def check_protection():
    import urllib.request
    repository = os.environ['GITHUB_REPOSITORY']
    if repository != 'tesserix/aws-foundation':
        raise ValueError('Unexpected delivery repository')
    def get(suffix):
        request = urllib.request.Request(
            f'https://api.github.com/repos/{repository}/environments/production{suffix}',
            headers={'Authorization': 'Bearer ' + os.environ['GH_TOKEN'],
                     'Accept': 'application/vnd.github+json'})
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    protected_environment(get(''), get('/deployment-branch-policies'))


def main():
    command = sys.argv[1]
    stack, sha, run = (os.environ[key] for key in ('STACK', 'GITHUB_SHA', 'GITHUB_RUN_ID'))
    if command == 'protection':
        check_protection()
    elif command == 'configure':
        config, role = configuration(stack, os.environ['GITHUB_REF'], os.environ['CONFIG'], os.environ['ROLES'])
        if os.environ.get('APPLY') == 'true':
            authorize(stack, sha, os.environ.get('AUTHORIZATION', ''))
        path = Path(STACKS[stack])
        (path / 'delivery.auto.tfvars.json').write_text(json.dumps(config))
        with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
            output.write(f'path={path}\nrole={role}\n')
    elif command == 'summary':
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as summary:
            summary.write(f'# {stack} at {sha}\nRun {run}\n\n')
            summary.write(summarize(json.load(sys.stdin)))
    elif command in ('seal', 'verify'):
        {'seal': seal, 'verify': verify}[command](Path('bundle'), stack, sha, run)
    else:
        raise ValueError('Unknown delivery command')


if __name__ == '__main__':
    try:
        main()
    except ConfigurationError as error:
        message = str(error)
        if os.environ.get('GITHUB_STEP_SUMMARY'):
            with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as summary:
                summary.write('## Delivery blocked before cloud authentication\n\n' + message + '\n')
        sys.exit(message)
    except (ValueError, KeyError):
        sys.exit('Delivery prerequisite or integrity check failed. Check the workflow runbook; no configuration values were logged.')
