# Oracle Free Tier Instance Creation (GitHub Actions)

Automate Oracle Cloud Free Tier instance creation using GitHub-hosted runners. The OCI CLI script retries creating an ARM instance (1 OCPU, 6 GB RAM) until capacity becomes available.

## How It Works

```
┌─────────────────────────────────────────────────────────┐
│  GitHub Actions (cron every 5 min)                      │
│                                                         │
│  1. Checkout repo                                       │
│  2. Write OCI API config and PEM key to ~/.oci          │
│  3. Run launch-oci.sh for up to ~350 minutes           │
│  4. Instance created? → Stop. Not yet? → Exit cleanly.  │
│  5. Upload logs as artifacts                            │
│  6. Cleanup sensitive files                             │
│                                                         │
│  Next cron trigger repeats the cycle.                   │
└─────────────────────────────────────────────────────────┘
```

## Prerequisites

- **Oracle Cloud account** with Free Tier eligibility
- **OCI API Key** — follow the [Oracle API Key Generation guide](https://docs.oracle.com/en-us/iaas/Content/API/Concepts/apisigningkey.htm) to create one
- **Existing subnet** — either from a running Micro instance or create one in the OCI console

## Setup

### 1. Fork / Clone This Repo

```bash
git clone https://github.com/Bunnal/oracle-freetier-instance-creation.git
cd oracle-freetier-instance-creation
```

### 2. Create GitHub Secrets

Go to your repo → **Settings** → **Secrets and variables** → **Actions** → **New repository secret**.

Create these secrets:

| Secret | Description |
|---|---|
| `OCI_TENANCY` | Tenancy OCID |
| `OCI_USER` | OCI API user OCID |
| `OCI_FINGERPRINT` | OCI API key fingerprint |
| `OCI_PRIVATE_KEY` | Full OCI API private key PEM |
| `COMPARTMENT_ID` | Compartment OCID |
| `SUBNET_ID` | Target subnet OCID |
| `IMAGE_ID` | Ubuntu image OCID |
| `SSH_KEY` | SSH public key |

Example private key secret:
```
-----BEGIN PRIVATE KEY-----
MIIEvgIBADANBg...
...
-----END PRIVATE KEY-----
```

### 3. Create GitHub Variable

Go to **Settings** → **Secrets and variables** → **Actions** → **Variables** tab → **New repository variable**.

| Name | Value |
|---|---|
| `INSTANCE_CREATED` | `false` |

> Set this to `true` after your instance is created to stop the cron schedule.

### 4. Configure Runner Selection (Render Free Tier)

The workflow wakes and selects a self-hosted GitHub Actions runner hosted on Render's Free Tier Web Service (`render.yaml` + `runner/Dockerfile`). If the runner is unavailable, it automatically falls back to `ubuntu-latest`.

1. **Create a Fine-Grained PAT for Render**: In GitHub → **Settings → Developer settings → Personal access tokens → Fine-grained tokens**, create a token scoped **only** to this repository with **Administration: Read and write**.
2. **Deploy the Render Blueprint**: In Render Dashboard → **Blueprints → New Blueprint Instance**, connect this repository. Render reads `render.yaml` (`oci-github-runner`, Free plan, `singapore` region, pre-baked `oci-cli` + `gh` + `jq`). Paste your Fine-Grained PAT into `GITHUB_PAT` and click **Apply**.
3. **Configure GitHub Variables & Secrets**:
   - `RUNNERS_TOKEN` (secret): Fine-grained PAT with **Administration: read** to check runner availability.
   - `RENDER_RUNNER_URL` (variable): Your Render service URL (e.g., `https://oci-github-runner.onrender.com`) so `select-runner` wakes the sleeping Free instance on demand.
   - Optional overrides: `SELF_HOSTED_RUNNER_NAME` (default `render-oci-runner`) and `SELF_HOSTED_RUNNER_LABEL` (default `self-hosted`).
4. **Remove old runners**: Delete any dead runner (e.g., `bunal-ubuntu-24-lts`) in **Settings → Actions → Runners**.

### 5. Trigger the Workflow

**Option A — Wait for cron:** The workflow runs automatically every 5 minutes.

**Option B — Manual trigger:** Go to **Actions** → **OCI Always Free Provisioning** → **Run workflow**.

## Monitoring

- **Live logs:** Actions tab → click on a running workflow → view step output
- **Artifacts:** Successful runs upload `INSTANCE_CREATED` (retained for 7 days)
- **Instance created?** Check for the `INSTANCE_CREATED` file in the workflow artifacts

## Stopping the Workflow

Once your instance is created:

1. Go to **Settings** → **Secrets and variables** → **Actions** → **Variables**
2. Edit `INSTANCE_CREATED` and set it to `true`
3. All future cron runs will be skipped automatically

## Script Configuration

The shell script requires `COMPARTMENT_ID`, `IMAGE_ID`, `SUBNET_ID`, and `SSH_KEY`.

Optional environment variables control retry and resource settings:

| Variable | Default | Description |
|---|---|---|
| `OCPUS` | `1` | Flexible ARM OCPU count |
| `MEMORY_GB` | `6` | Flexible ARM memory in GB |
| `BOOT_VOLUME_GB` | `100` | Boot volume size in GB |
| `AVAILABILITY_DOMAIN` | Auto-discovered | Optional repository variable with the exact OCI availability-domain name |
| `SLEEP_SECONDS` | `30` | Seconds between retries |
| `MAX_ATTEMPTS` | `8` | Maximum attempts per run |
| `REQUEST_TIMEOUT_SECONDS` | `45` | Maximum seconds for one OCI launch request |

## Local Development

You can still run the script locally without GitHub Actions:

```bash
# Configure ~/.oci/config and install OCI CLI
python3 -m pip install --user oci-cli

export COMPARTMENT_ID="ocid1.compartment..."
export IMAGE_ID="ocid1.image..."
export SUBNET_ID="ocid1.subnet..."
export SSH_KEY="$(cat ~/.ssh/id_rsa.pub)"

chmod +x launch-oci.sh
./launch-oci.sh
```

## Credits

- [mohankumarpaluru](https://github.com/mohankumarpaluru/oracle-freetier-instance-creation) — Original project
- [Oracle Launch Instance API](https://docs.oracle.com/en-us/iaas/api/#/en/iaas/20160918/Instance/LaunchInstance)
- [LaunchInstanceDetails](https://docs.oracle.com/en-us/iaas/api/#/en/iaas/20160918/datatypes/LaunchInstanceDetails)

## License

[MIT](LICENSE)
