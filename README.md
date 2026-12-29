# Wazuh SSH Key Detection and Response

Detects when someone plants an SSH key on a Linux server, opens a Jira ticket, asks an analyst in Slack, and removes the key after approval. The detection rules are stored as code and tested against a real attack on every push.

**Why it matters:** an attacker who adds their own key to `authorized_keys` can keep logging in, even after the password is changed ([MITRE ATT&CK T1098.004](https://attack.mitre.org/techniques/T1098/004/)).

## Demo

**1. The analyst gets the alert in Slack and chooses what to do.**

![Slack message with the alert details and the Ignore and Remove key buttons](docs/slack-approval.png)

**2. After approval, the key is removed and the result is written to the Jira ticket.**

<img src="docs/jira-ticket.png" width="500" alt="Jira ticket with the alert details and a comment confirming that the key was removed">

The images come from the lab. The internal IP address is hidden.

## How it works

```mermaid
flowchart TD
    A[SSH key added on a Linux server] --> B[Wazuh raises rule 100201 or 100202]
    B --> C[n8n receives the alert]
    C --> D[Jira ticket is created]
    D --> E{Analyst decides in Slack}
    E -- Ignore --> F[Decision is written to the ticket]
    E -- Remove key --> G[Wazuh runs the removal script on the server]
    G --> H[n8n compares the file hash with the one before the attack]
    H --> I[Result is written to the ticket]
    G -- Error --> J[Ticket says the removal failed]
```

The same flow in n8n:

![n8n workflow with approval, removal, result check, and failure branches](docs/n8n-workflow.png)

| Tool | Role |
|---|---|
| Wazuh 4.14 | Detects the change and runs the removal script |
| n8n 3 | Connects the steps |
| Jira Service Management | Keeps the record of each case |
| Slack | Notifies the analyst and collects the decision |
| GitHub Actions | Tests the rules and the removal script |

## Detection rules

| Rule | Level | Fires when |
|---|---|---|
| `100200` | 5 | `authorized_keys` changes in any way, including a key being removed |
| `100201` | 12 | A key is added to an existing file |
| `100202` | 12 | A new `authorized_keys` file is created |

Wazuh watches the files through one shared agent group configuration, so no manual setup is needed on each server.

## Automated tests

Each push starts a clean Ubuntu machine, installs Wazuh, and checks that:

1. The rules load without errors.
2. Creating the file, adding a key, and removing a key each fire the expected rule.
3. Removing a key does not raise a high alert.
4. The removal script deletes several attacker keys at once and keeps the admin key.
5. The removal script refuses other files and cannot be tricked by a symlink.

To prove that the tests catch mistakes, I broke rule `100201` on purpose in [pull request 1](https://github.com/Zenaxy/wazuh-detection-as-code/pull/1). The test failed, and the change was not merged.

## Design decisions

- **A person approves the removal.** The new key could belong to a real administrator.
- **"Command sent" is not treated as success.** Wazuh only confirms that it sent the command, so n8n also checks that the file hash matches the one before the attack.
- **Failures are visible.** If the Wazuh API cannot be reached, the ticket says that the key may still be there.
- **Jira is not a single point of failure.** If the ticket cannot be created, the Slack message is still sent.
- **Least privilege.** The n8n account in Wazuh has two permissions on one agent: `active-response:command` and `syscheck:read`.
- **The script can do one thing.** It only edits `authorized_keys` files and drops from root to the file owner first.

## Tested in the lab

| Test | Result |
|---|---|
| Add a key, choose **Remove key** | Key removed and ticket updated |
| Add a key, choose **Ignore** | Key kept and decision recorded |
| Add two keys at once, choose **Remove key** | Both removed |
| Stop Wazuh, then choose **Remove key** | Ticket reports the failure |

## Repository

| Path | Content |
|---|---|
| `rules/` | Detection rules |
| `agent-config/` | File monitoring settings for the agent group |
| `wazuh/integration.xml` | Sends the selected alerts to n8n |
| `response/custom-n8n` | Delivers an alert to n8n |
| `response/remove-ssh-key` | Removes keys on the affected server |
| `n8n/` | Docker Compose file and workflow |
| `docs/` | Images for this README |
| `tests/` | Attack test and removal script test |

## Setup

You need a Wazuh 4.14 manager, a Linux agent with Python 3, a host with Docker, a Slack app, and a Jira Service Management site.

1. **Rules:** copy `rules/ssh_key_rules.xml` to `/var/ossec/etc/rules/` on the manager. Add `agent-config/agent.conf` to the agent group.
2. **Removal script:** on the agent, copy `response/remove-ssh-key` to `/var/ossec/active-response/bin/`.
3. **Integration script:** on the manager, copy `response/custom-n8n` to `/var/ossec/integrations/`.
4. **Permissions:** set both scripts to `root:wazuh` and mode `750`.
5. **n8n:** replace `N8N_HOST` in `n8n/compose.yaml`, run `docker compose up -d`, then import `n8n/ssh-key-response.json`.
6. **Credentials:** in n8n, add the webhook header `X-Wazuh-Token`, Slack, Jira, and Wazuh API accounts. Select your Jira project and issue type, then replace `WAZUH_HOST` and `YOUR_SITE` in the workflow.
7. **Integration:** fill in `wazuh/integration.xml`, append it to `ossec.conf`, and restart the manager.
8. Publish the workflow and add a test key on the agent.

The attack tests delete and overwrite `authorized_keys`. Run them only on a disposable machine.

## Known limits

- Automatic removal is tested for keys added to an existing file (`100201`). It is not yet tested for a newly created file (`100202`).
- The Slack buttons open an n8n link. The ticket records the decision, but not who made it.
- If the file changes again before the check, the ticket asks for a manual review.
- The lab uses plain HTTP for n8n and a self-signed Wazuh certificate. Use trusted HTTPS certificates in production.
