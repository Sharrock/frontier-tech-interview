# Azure DevOps pipeline package — Tour of Heroes

Everything you need to stand up the CI/CD pipeline described in
`source_documents/DevOps-Test - 2026 v1.0.md`: two YAML pipelines, the reusable
job templates they call, the Dockerfile the image is built from, the Bicep file
that creates the Azure resources, and shell scripts for the awkward parts.

This document is written for someone who has used Azure DevOps in a browser
before but has never created a pipeline from YAML, and has never used the Azure
CLI for DevOps work. **Work top to bottom; do not skip step 3.** Every command
you need is written out in full.

---

## Contents

| Want to | Go to |
|---|---|
| Know what gets built and which files do what | [Overview](#overview-what-you-are-building) |
| Put your own names on things | [Placeholders and naming](#placeholders-and-naming) |
| Set up the command line (install, sign in, PAT) | [Steps 1–4](#step-1--install-the-tools) |
| Create the project and import the app | [Step 5](#step-5--create-the-project-import-the-app-and-connect-it-to-azure) |
| Create the Azure resources | [Steps 6–7](#step-6--create-the-azure-resources-from-code) |
| Create the pipelines | [Step 8](#step-8--create-the-two-pipelines) |
| Run it | [Step 9](#step-9--run-the-cicd-pipeline-for-the-first-time) |
| Add a production approval | [Step 10](#step-10--add-a-human-approval-before-production) |
| Protect `main` | [Step 11](#step-11--protect-main-with-branch-policies) |
| Prove it works | [Step 12](#step-12--verify-the-application-is-really-running) |
| Give someone read-only access to the runs and logs | [Extras beyond the brief](#extras-beyond-the-brief) |
| Change something later | [Step 13](#step-13--customising-it-for-your-own-setup) |
| Tear it down | [Step 14](#step-14--tear-it-down) |
| Something broke | [Troubleshooting](#troubleshooting) |
| Check the brief is covered | [Requirements traceability](#requirements-traceability) |

---

## Overview: what you are building

One pipeline runs on every push to `main`, and a second one runs on every pull
request.

```mermaid
flowchart LR
  subgraph Pipeline["Tour of Heroes - CI-CD  (azure-pipelines.yml)"]
    A[Build_Test<br/>restore, lint, build,<br/>unit tests, publish artifact] --> B[Container_Image<br/>build Docker image,<br/>push to ACR]
    B --> C[Deploy_Dev<br/>Container Apps<br/>dev]
    C --> D[Verify_Dev<br/>HTTP + version check]
    D --> E[Deploy_Prod<br/>needs approval<br/>Container Apps<br/>prod]
    E --> F[Verify_Prod<br/>HTTP + version check]
  end
  subgraph PRP["PR Validation  (azure-pipelines-pr.yml)"]
    P1[Restore, lint, build,<br/>unit test] --> P2[Docker build<br/>no push]
  end
```

The same image tag that is tested in dev is what runs in prod (nothing is
rebuilt for prod).

### The files, and where each one goes

| This folder | You put it here | What it is |
|---|---|---|
| `azure-pipelines.yml` | **app repo root** | the CI/CD pipeline |
| `azure-pipelines-pr.yml` | **app repo root** | the pull-request validation pipeline |
| `ci/` | **app repo root, keep the structure** | job templates, scripts, karma config the YAML refers to by path |
| `docker/` | **app repo root, keep the structure** | `Dockerfile` + `nginx.conf` referenced by the build |
| `.dockerignore` | **app repo root** | keeps `node_modules` out of the image build context |
| `infra/main.bicep`, `infra/params.dev.json` | **this package** (or your infra repo) | the Azure resources |
| `scripts/deploy-infra.sh` | **this package** | wrapper for `az deployment group create` |
| `scripts/create-branch-policies.sh` | **this package** | enforced branch protection |
| `docs/branching-and-commits.md` | the app repo (suggested) or this package | the branching + commit convention |
| `readme.md` | this package | this document |

> **Paths matter.** The YAML calls things by path — `ci/templates/job-node-build.yml`,
> `ci/scripts/build-and-push-image.sh`, `docker/Dockerfile`. If you move a file,
> you change the YAML.

---

## Placeholders and naming

Anywhere you see `<angle-brackets>`, substitute your own value and keep the
quotes.

| Placeholder | Example | Where to find it |
|---|---|---|
| `<org>` | `contoso` | the bit after `dev.azure.com/` in your URL |
| `<project>` | `tour-of-heroes` | you create it in step 5 |
| `<app-repo>` | `angular-tour-of-heroes` | the repo you import the app into |
| `<subscription-name>` | `Visual Studio Enterprise` | `az account list -o table` |
| `<resource-group>` | `rg-frontier-tour-of-heroes` | you create it in step 6 |

The defaults baked into the files (**you can keep them for the exercise**):

| Name | Default | Where it must match |
|---|---|---|
| Service connection | `arm-frontier-tour-of-heroes` | exact name in Project settings → Service connections, and `azureServiceConnection` in `ci/variables/common.yml` |
| Resource group | `rg-frontier-tour-of-heroes` | `resourceGroupName` in `common.yml`, and what you deploy in step 6 |
| Azure Container Registry | `frontieracrdev01` | `acrName` in `common.yml`, and `acrName` in `infra/params.dev.json` (globally unique — likely rename) |
| Image repository in the registry | `tour-of-heroes` | `imageRepository` in `common.yml` |
| Container Apps | `app-tour-of-heroes-dev`, `app-tour-of-heroes-prod` | `containerAppDevName` / `containerAppProdName` in `common.yml`, and `infra/params.dev.json` |
| Protected branch | `main` | `mainBranch` in `common.yml`, and the branch you rename to in step 5 |

---

## Step 1 — Install the tools

You need three things. Skip what you already have (each check is shown first).

**1.1 Git**

```bash
git --version
```

If missing: <https://git-scm.com/downloads>.

**1.2 The Azure CLI**

```bash
az version
```

If that says "not recognised", install it:

| Your OS | Install with |
|---|---|
| Windows | `winget install -e --id Microsoft.AzureCLI` (or download from <https://learn.microsoft.com/cli/azure/install-azure-cli-windows>) |
| macOS | `brew update && brew install azure-cli` |
| Ubuntu / Debian | `curl -sL https://aka.ms/InstallAzureCLIDeb \| sudo bash` |

Close and re-open your terminal afterwards, then re-run `az version` — it must
print JSON including `"azure-cli": "2.x.x"`.

**1.3 The Azure DevOps CLI extension**

```bash
az extension add --name azure-devops
az extension list -o table      # must list azure-devops
```

**1.4 Bicep and Docker — you do *not* need to install these**

* `az bicep ...` installs the Bicep CLI on first use, automatically. That is the
  form used throughout this document.
* The Docker image is built **on the Azure-hosted agent** by Microsoft-hosted
  pipeline tasks. You never need Docker on your laptop.

**1.5 (Optional) Node 10, to run the app's unit tests locally**

The application is Angular 6 (2018) and only builds on Node 10. The pipeline
installs Node `10.24.1` itself, so this is only if you want a local loop — use
[NVM](https://github.com/coreybutler/nvm-windows) and
`nvm install 10.24.1`. If you don't, don't: step 9 tests it for you.

> The pipeline pins Node 10 on purpose: Angular 6 / webpack 4 / node-sass 4 fail
> on Node 12+. Do not "tidy up" that version number.

---

## Step 2 — Sign in to Azure from the command line

```bash
az login
```

A browser opens; sign in with the account that has access to your Azure
subscription. It prints a JSON list of every subscription you can reach.

**Pick the subscription the app will live in:**

```bash
az account set --subscription "<subscription-name>"
az account show -o table                # confirms name + id
```

**Check you can actually create things there** (this also gives you the
resource group for step 6):

```bash
az group create --name rg-frontier-tour-of-heroes --location australiaeast
az provider register --namespace Microsoft.App       # Container Apps
az provider show -n Microsoft.App --query registrationState -o tsv   # expect: Registered
```

| Outcome | What it means |
|---|---|
| The group is created | you are good — you need **Owner**, or **Contributor** on the subscription plus permission to assign roles |
| `AuthorizationFailed` / `does not have authorization to perform action Microsoft.Resources/subscriptions/resourceGroups/write` | wrong account or wrong subscription — `az logout` then `az login` with the right one |
| `NeedToRegisterMicrosoft.AppRegistrationProvider` / Container Apps errors later | run the `az provider register` line, wait ~60 s, then re-run the `az provider show` check until it prints `Registered` |

> If your organisation requires it, `az login` will prompt for MFA. If the
> browser flow is blocked, use `az login --use-device-code`.

---

## Step 3 — Give the command line access to Azure DevOps

**This is the step people get stuck on, and no error message mentions it.**

`az login` authorises the CLI against **Azure**. Azure DevOps is a **different
security boundary**, so every `az repos`, `az pipelines`, `az boards` command
fails with a wall of XML until you do this part. There are two ways in; use the
PAT one.

**3.1 Create a Personal Access Token**

1. Go to `https://dev.azure.com/<org>` → (top right) **User settings** →
   **Personal access tokens** → **+ New Token**.
2. Settings:

   | Field | Value |
   |---|---|
   | Name | `cli-<your-initials>` |
   | Organization | `All accessible organizations` |
   | Scope | **Custom defined** → tick these |

   | Area | Permission | Needed for |
   |---|---|---|
   | Code | Read, write, & manage | `az repos create` + Git push (5.2) |
   | Build | Read & execute | `az pipelines create` / `run` / `runs list` (steps 8–9) — this is the highest option the Build scope offers |
   | Agent Pools | Read & manage | queueing the pipelines on the Microsoft-hosted agents |
   | Project and Team | Read, write, & manage | `az devops project create` (5.1) and the `az repos policy …` calls in step 11 — includes the *Manage policies* right |
   | Security | Manage (the only option) | reading the service connection's service principal (step 7) |

   > Microsoft renames these scope groups from time to time — if a label looks
   > slightly different from the table above, match it by the *Needed for*
   > column rather than the name.

3. Set an expiry (7 days is plenty) and click **Create**.
4. **Copy the token immediately** — the page never shows it again. Keep it in a
   password manager. It is a password: never commit it, never paste it into an
   issue.

**3.2 Hand it to the CLI**

`az devops login` reads the token from an environment variable (Linux/macOS) or
from stdin (any OS). Do **not** put it on the command line — it would sit in
your shell history.

Linux / macOS / Git Bash:

```bash
export AZURE_DEVOPS_EXT_PAT='<your-pat>'
az devops login --organization https://dev.azure.com/<org>
```

*Alternatively*: `echo '<your-pat>' | az devops login --organization https://dev.azure.com/<org>`

**Clear it when you have finished the steps below** (each command runs in a new
shell anyway, so you will normally re-set it per session):

```bash
unset AZURE_DEVOPS_EXT_PAT       # bash
# PowerShell: Remove-Item Env:AZURE_DEVOPS_EXT_PAT
```

Windows PowerShell - paste at the prompt so the token never lands in a script
file or your shell history:

```powershell
$env:AZURE_DEVOPS_EXT_PAT = Read-Host "Paste PAT"   # type/paste, then Enter
az devops login --organization https://dev.azure.com/<org>
Remove-Item Env:AZURE_DEVOPS_EXT_PAT                # login is cached, clear it
```

`az devops login` picks the token up from `AZURE_DEVOPS_EXT_PAT` automatically
(you can also pipe it: `Read-Host "Paste PAT" | az devops login --organization https://dev.azure.com/<org>`),
and it stores the credential in the OS credential store, so clearing the
variable afterwards does not log you out.

> **If `az devops login` still prompts `Token:` with the variable set** (older
> `azure-devops` extension builds don't read it at login time): skip the login
> entirely. The `az repos`, `az pipelines` and `az devops` commands honour
> `AZURE_DEVOPS_EXT_PAT` directly, so everything in the steps below works from
> any shell where the variable is set — you just have to re-set it in every
> new terminal.

In PowerShell the least painful way to set it is `$env:AZURE_DEVOPS_EXT_PAT =
Get-Clipboard` after clicking the **copy icon** on the token page — a standard
token is 52 characters ending in `=`, so `$env:AZURE_DEVOPS_EXT_PAT.Length` is
a quick integrity check without printing the secret.

**3.3 Test it**

```bash
az devops project list --organization https://dev.azure.com/<org> -o table
```

You should see a table of projects.

| If you still see | Do |
|---|---|
| `TF400813 … Resource not available for anonymous access` / `VS402582` | the token wasn't picked up → re-set the env var in *this same* terminal (see 3.2); `az devops login` is optional — the commands honour the variable directly |
| `A generic error occurred ... Token` | the token expired or lacks the scope → make a new one |
| `Azure Active Directory authentication is not supported` | use a PAT, or `az devops login --use-azure-ad` (works for AAD-registered orgs) |

---

## Step 4 — Save the organisation and project so you can stop typing them

```bash
az devops configure --defaults organization=https://dev.azure.com/<org>,project=tour-of-heroes
az account set --subscription "<subscription-name>"     # re-set: new shell
az config get                                                   # shows both defaults
```

Both DevOps defaults matter: `az repos …`/`az pipelines …` commands fail with
**`--project must be specified`** if only the organisation is set — some
commands take `--project` explicitly (steps 5–6 do), but `az pipelines list`,
`az pipelines run` and step 11's policy script do not. From now on
`az repos …`, `az pipelines …` and `az deployment group create …` work with no
`--organization` / `--subscription` arguments. `az devops configure` writes to a
config file, so it survives new terminals (unlike the PAT env var — re-export
that per shell). Run `az devops configure --list` to see what is stored.

---

## Step 5 — Create the project, import the app, and connect it to Azure

Do these four things in order. They all live in one step because each one is
referenced by a file in this package.

### 5.1 Create the Azure DevOps project

Browser (recommended for a one-off — you get to see the options):
`https://dev.azure.com/<org>` → **New project** → name it
`tour-of-heroes`, visibility **Private**, summary "Tour of Heroes CI/CD",
**Advanced** → Version control system **Git** → **Create**.

Command line:

```bash
# add --process "Agile" | "Basic" | "Scrum" | "CMMI" if you need a specific
# work-item process; it makes no difference to these pipelines.
az devops project create --name tour-of-heroes --visibility private
az devops project show --project tour-of-heroes -o table
```

### 5.2 Import the Angular application

Bring in the sample application under test (any fork of
`johnpapa/angular-tour-of-heroes` will do):

```bash
az repos create --name angular-tour-of-heroes --project tour-of-heroes
git clone https://github.com/johnpapa/angular-tour-of-heroes.git
cd angular-tour-of-heroes
git remote set-url origin https://dev.azure.com/<org>/tour-of-heroes/_git/angular-tour-of-heroes
git push origin master --tags
```

Git will prompt for credentials. **Use a PAT, not your password** (passwords are
disabled for Git on Azure DevOps): username = anything (use your e-mail),
password = a PAT with Code read/write.

### 5.3 Rename the default branch `master` → `main`

Upstream is `master`; the rest of this package assumes `main`.

> **Right repo, wrong twin.** Creating the project also created an *empty* repo
> named `tour-of-heroes`; everything in this package lives in
> **`angular-tour-of-heroes`**. If a Repos page says "is empty. Add some code!",
> you are looking at the twin — use the repo switcher (dropdown, top-left of
> Repos → Files) and never click **Initialize** on the twin. An empty repo also
> has no Branches page to rename anything in, which is how people conclude the
> rename option is "missing".

```bash
# branches are "refs" in this CLI — heads only, shown as refs/heads/<name>
az repos ref list --repository angular-tour-of-heroes --filter heads/ -o table
git push origin master:main
git push origin --delete master    # only after the default branch is switched, below
```

Then switch the default in Azure DevOps: **Repos → Branches → `master` → ••• →
Rename branch** → `main` (or set the default directly under **Repos → Branches →
`master` ••• → Set as default branch**). Renaming is a browser-only operation —
`az repos update --default-branch` can point the default at a ref but does not
rename `master` itself — so re-run the `az repos ref list` line above
afterwards and confirm `main` is the only branch left.

> The pipelines in this package trigger on **both** `main` and `master`, so if you
> skip the rename nothing is broken — but the pull-request pipeline's branch
> filter and the policy script both default to `main`, so rename it now while it
> is free.

### 5.4 Create the Azure service connection

This is the credential the pipelines use to talk to Azure.

**Project settings → Service connections → New service connection → Azure Resource
Manager.** Current builds show one **Save** form (older ones a paged wizard —
the fields mean the same thing either way):

| Field | Value |
|---|---|
| Identity type | **App registration (automatic)** — this is the old "Service principal (automatic)", renamed; Azure DevOps creates the Entra app itself and grants it permissions at the scope you pick |
| Credential | **Workload identity federation** — a federated credential instead of a password, so nothing expires mid-exercise; take it even if a secret option is offered |
| Scope level | **Subscription** |
| Subscription | your own; if the dropdown is empty use the link/sign-in prompt it offers |
| Resource group | **Select `rg-frontier-tour-of-heroes`** — you created it in step 2, and everything the pipeline's identity touches (registry + both Container Apps) lives inside it, so the automatic role grant can be scoped to that group instead of the whole subscription (least privilege). Ignore any pre-selected `VisualStudioOnline-…` group — that is a leftover from another service. If your dropdown is missing your group, leave it blank for subscription scope instead |
| Service Connection Name | `arm-frontier-tour-of-heroes` — must match `azureServiceConnection` in `ci/variables/common.yml` exactly |
| Service Management Reference / Description | leave empty / optional |
| Security | tick **Grant access permission to all pipelines** |

Click **Save**. The new connection's page shows a **Manage App registration**
link and a *Workload Identity federation details* panel (issuer + subject
identifier) — but **not** the identity's name. Azure DevOps mints the Entra app
as **`<org>-<project>-<service-connection-guid>`** (e.g.
`sharrock-demo-tour-of-heroes-bd2d1393-…`). Find its object id either way:

- click **Manage App registration** → the Entra app opens in the portal; copy
  the **Object (client) id**; or
- from a logged-in `az` shell:
  `az ad sp list --all --query "[?starts_with(displayName,'<org>')].{name:displayName,id:id}" -o table`
  (ignore first-party Microsoft entries; the org-prefixed one is yours).

You need that id for the AcrPush role assignment below.

If you'd rather use the CLI (and accept the risk): `az devops service-connection
create` exists, but it requires the service principal's **client secret
in plain text on the command line** and therefore in your shell history — which
is why this guide points at the browser.

Also give the pipeline permission to push images: **Container Registry →
your registry → Access control (IAM) → Add role assignment → Role:
AcrPush → Assign access to: User, group, or service principal → find the
Azure DevOps app you noted above (a *Member*-type search hit) → Save.** Do
this after creating the registry in step 6.

Also **disable admin user** on the registry (Networking or Keys pane → Admin user
= Disabled). The pipeline authenticates with Azure AD instead; leaving admin
enabled means an image-pull password exists that nobody rotates.

---

## Step 6 — Create the Azure resources from code

> **Windows readers:** the wrapper scripts in steps 6, 11 and 12 are **bash** —
> PowerShell cannot run them. Use **Git Bash** (installed with Git for Windows;
> if `git` works, you have it): cd to this `azure-devops-pipeline` folder and
> run the scripts exactly as written, `az` is on PATH inside it. WSL or Azure
> Cloud Shell work too. Alternatively skip the wrappers and run the plain `az`
> commands below — the only Windows adjustment is the deployment name: in
> PowerShell use `$(Get-Date -Format 'yyyyMMddHHmm')` where the block shows
> `$(date +%Y%m%d%H%M)`.

**Open a terminal in this `azure-devops-pipeline` folder** (the one containing
this readme and `infra/`), then:

```bash
export SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
export RESOURCE_GROUP="rg-frontier-tour-of-heroes"       # created in step 2
export LOCATION="australiaeast"                          # must match the group's region

az deployment group create \
  --name "tour-of-heroes-infra-$(date +%Y%m%d%H%M)" \
  --resource-group "$RESOURCE_GROUP" \
  --template-file infra/main.bicep \
  --parameters infra/params.dev.json \
  --parameters acrName=frontieracrdev01 \
  --no-wait
```

`--no-wait` returns immediately; watch the portal **Deployments** blade or
`az resource list -g "$RESOURCE_GROUP" -o table` for the six resources going
`Succeeded`. Container App revisions occasionally take longer than ARM's own
write timeout — waiting in the terminal (`--verbose` or not) then reports
`Failed` for a deployment Azure ultimately completes; with `--no-wait` you read
the final truth from the resource list instead. Either way, get the outputs via
step 7 (`az deployment group show`), which works no matter how you waited.

**Recommended: use the wrapper**, which checks your inputs first and prints the
deployment outputs when it finishes:

```bash
bash scripts/deploy-infra.sh
```

The wrapper takes **no command-line flags** — you change its behaviour with
environment variables (it defaults to the same resource group, region and
parameter file as the block above, and it does not pass `--name`, so Azure names
the deployment `main`):

```bash
# all optional — shown with their defaults
RESOURCE_GROUP="rg-frontier-tour-of-heroes" \
LOCATION="australiaeast" \
USE_PARAMS_FILE=1 \
bash scripts/deploy-infra.sh
```

Expect 5–10 minutes. The deployment creates:

- Log Analytics workspace,
- Container Apps **managed environment**,
- Azure Container Registry (admin user disabled),
- a **user-assigned managed identity** granted **AcrPull** on the registry, which
  lets the Container Apps pull images without any registry password,
- two Container Apps (`dev` and `prod`), **seeded** on the
  `nginxinc/nginx-unprivileged` default page listening on **8080** with an
  external HTTP ingress. The seed deliberately shares the port the real app
  listens on: a Container App's ingress `targetPort` is fixed when the app is
  created (the CLI cannot change it afterwards), so the first pipeline run
  swaps the image only. Do not expect Tour of Heroes until a pipeline run
  finishes.

What you can change in `infra/params.dev.json`: `acrName`, the app names,
`acrSku`, replica counts, `containerCpu` (`0.25`/`0.5`/`1`/`2`),
`containerMemory` (`seedTargetPort` is not in the file — its default of 8080
lives in `infra/main.bicep`). See the Bicep file for the full list with
descriptions.

> The apps start from a placeholder image (`nginxinc/nginx-unprivileged:stable-alpine`,
> which serves nginx's "Welcome" page on 8080). That is deliberate: the
> pipeline replaces the image on its first deploy run. The seed listens on the
> **same port** as the app (8080) because the ingress `targetPort` is immutable
> once the Container App exists — seeding on a different port (the old
> hello-world-on-80 design here) creates a port you can never switch to the
> app's, which is the classic "Operation expired" failure (see
> Troubleshooting).

---

## Step 7 — Record the outputs

```bash
# --name is "main" if you used scripts/deploy-infra.sh, or the --name value you
# passed to `az deployment group create` if you typed it yourself.
az deployment group show \
  --name main \
  --resource-group "$RESOURCE_GROUP" \
  --query properties.outputs -o json
```

If you forget the name, list the deployments in the group and read the `Name`
column (`az deployment group list --resource-group "$RESOURCE_GROUP" --output table`,
or the **Deployments** blade of the resource group in the portal).

Write these down — step 12's manual check uses two of them:

| Output | Why |
|---|---|
| `devUrl` | the dev app URL (e.g. `https://app-tour-of-heroes-dev.<region>.azurecontainerapps.io`) |
| `prodUrl` | the prod app URL |
| `acrLoginServer` | `<acr>.azurecr.io` |
| `containerAppsEnvironmentId` | only needed if you go looking in the portal |

If you used `scripts/deploy-infra.sh`, it already printed these same values at the
end of the run (as an Azure CLI table), so you do not need the `az deployment
group show` command above unless you want them again later.

---

## Step 8 — Create the two pipelines

**8.1 Copy the pipeline files into the app repository** and push them to `main`:

```bash
cd <wherever angular-tour-of-heroes lives>
# from the azure-devops-pipeline folder:
cp azure-pipelines.yml azure-pipelines-pr.yml .dockerignore .
cp -r ci docker docs .
git add azure-pipelines.yml azure-pipelines-pr.yml .dockerignore ci docker docs
git commit -m "ci: add Azure DevOps CI/CD and PR validation pipelines"
git push origin main
```

Keep `ci/` and `docker/` with their internal structure — the YAML addresses
those files by path.

**8.2 Create pipeline 1 (the CI/CD one):**

```bash
az pipelines create \
  --name "Tour of Heroes - CI-CD" \
  --description "Build, test, containerise, deploy to dev and prod" \
  --repository angular-tour-of-heroes \
  --repository-type tfsgit \
  --branch main \
  --yml-path azure-pipelines.yml \
  --skip-first-run
```

**8.3 Create pipeline 2 (pull-request validation):**

```bash
az pipelines create \
  --name "PR Validation" \
  --description "Validation checks for pull requests into main" \
  --repository angular-tour-of-heroes \
  --repository-type tfsgit \
  --branch main \
  --yml-path azure-pipelines-pr.yml \
  --skip-first-run
```

**8.4 Create the two Azure DevOps environments** — the deploy/verify jobs
declare `environment: dev` / `environment: prod`, and Azure DevOps will not
queue the pipeline at all if they don't exist yet (the symptom is step 9's
`Could not queue the build because there were validation errors or warnings`,
with no detail in the CLI). **Pipelines → Environments → + Create environment**,
twice: name one exactly `dev` and one exactly `prod`. Leave scope unset and add
no protection for now — step 10 adds the approval to `prod`.

**8.5 Confirm both pipelines exist:**

```bash
az pipelines list -o table
```

> **Why two pipelines?** A pipeline triggered by an unmerged pull request must
> never be able to reach the registry or an environment. Keeping the "safe" steps
> in `azure-pipelines-pr.yml` makes that structurally impossible instead of a
> matter of care.
>
> If `az pipelines create` isn't available in your extension version: **Pipelines
> → New pipeline → Azure Repos Git → `<app-repo>` → Existing Azure Pipelines YAML
> file → pick the file → Configure → Save and run**, once per file. The CLI flags are
> equivalent (`az pipelines create --help` lists them).
>
> Note the difference between the two "names": `--name` above is what the
> **pipeline** is called (and what branch policies and `az pipelines run --name`
> refer to). The top-level `name:` inside each YAML file is unrelated — it sets
> the **build number** format (`212.1`, `PR-3`, …), which is also where
> `<Build.BuildId>` in the image tag comes from.
>
> Flag names in the Azure DevOps CLI change between extension versions. If any
> flag above is rejected, re-run the same command with `--help` appended
> (`az pipelines create --help`) and match the names, or create the pipeline in
> the console using the route described at the end of step 8.

---

## Step 9 — Run the CI/CD pipeline for the first time

Do this **before** adding branch policies — the policies point at the pull-request
pipeline by name, which only exists after step 8.

```bash
az pipelines run --name "Tour of Heroes - CI-CD" --branch main

# the pipeline ID is printed by `az pipelines create` in step 8; it's also the
# number at the end of that pipeline's URL in the console
az pipelines runs list --pipeline-ids <pipeline-id> --output table
az pipelines runs show --id <run-id> --output table
```

(Or: **Pipelines → All → Tour of Heroes - CI-CD → Run new pipeline → Run**.)

What should happen, in order:

| Stage | Runs | Expected time |
|---|---|---|
| `Build_Test` | Node 10.24.1, cached `npm ci`, TSLint, `ng build --prod`, Karma unit tests headless with coverage, publishes the `drop` and `build-info` artifacts | 3–6 min |
| `Container_Image` | builds `docker/Dockerfile`, pushes `<acr>.azurecr.io/tour-of-heroes:1.0.<RunId>` (plus `latest` on the main branch) | 2–4 min |
| `Deploy_Dev` | `az containerapp update` to the new tag, then waits for **that** revision to report `Healthy`/`Running` (bails out early on `ActivationFailed`/`CrashLoopBackOff` and prints the replica's own failure reason) | 2–4 min |
| `Verify_Dev` | `GET /healthz` = 200, page contains the `<my-root>` app shell, `/build-info.txt` reports the tag just deployed | 1 min |
| `Deploy_Prod` → `Verify_Prod` | same, into prod | 3–5 min |

Open the app URL from step 7 — you should see the Tour of Heroes page, and
`<your-dev-url>/build-info.txt` should show `version=1.0.<RunId>`.

**Two things you may see the first time:**

1. `Deploy_Dev` fails with `ResourceNotFound` on the container app → the resource
   group / names in `ci/variables/common.yml` do not match what you deployed in
   step 6. Fix `common.yml`, commit, push, re-run.
2. `Container_Image` fails with `unauthorized` on push → you skipped the **AcrPush**
   role assignment in step 5.4.

---

## Step 10 — Add a human approval before production

The prod stages are declared with `environment: prod`. If you created `dev` and
`prod` in step 8.4, this is just adding the gate; otherwise create `prod` first
(**Pipelines → Environments → + Create environment**, exact name):

Then **Pipelines → Environments → prod → Protection → Approvals and
supervisory inspections → + Enable approvals** → set "Required approvers" to your
list. Do the same on the `dev` environment if you want dev gated too (not
required).

Effect: `Deploy_Prod` sits in **Waiting**, and a **Pending approval** banner
appears on the run. Approve it — in the browser, or:

> Note: `Verify_Prod` also targets the `prod` environment, so when approvals are
> on, the run pauses **twice** (once per prod deployment job). If that annoys
> you, remove `environmentName` from the `Verify_Prod` template call in
> `azure-pipelines.yml` and let only the deploy be gated.

```bash
az pipelines runs list --pipeline-ids <pipeline-id> --output table
# approvals themselves are console-only today: Pipelines → the run → Review pending checks
```

There is no production approval in the dev path by design: dev should be a fast,
automatic loop.

---

## Step 11 — Protect `main` with branch policies

`docs/branching-and-commits.md` *describes* the convention; this makes Azure
DevOps *enforce* it. Read section 4 of that document once — it explains
permissions versus policies — then run the script.

```bash
export AZURE_DEVOPS_ORG="<org>"
export AZURE_DEVOPS_PROJECT="tour-of-heroes"
export AZURE_DEVOPS_REPO="angular-tour-of-heroes"
export PROTECTED_BRANCH_REF="refs/heads/main"
export PR_PIPELINE_NAME="PR Validation"      # exactly the name from step 8.3
bash scripts/create-branch-policies.sh
```

It creates five blocking policies on `main`:

| Policy | Effect |
|---|---|
| Build validation → `PR Validation` | a PR cannot merge until that pipeline is green |
| Require 1 reviewer, resets on new pushes | no self-merges, and approvals can't be pre-emptively granted |
| Require comment resolution | feedback must be addressed |
| Require linked work items | every change is traceable to a Board item |
| Limit merge strategy (squash) | `main` history is one commit per PR |

The script attempts each policy independently and **never aborts the run**: if
the CLI extension on your machine spells a flag differently, it prints exactly
which policy is missing and the console path to set it by hand. Finish by working
through the printed checklist and comparing it against
**Repos → `<app-repo>` → Branches → `main` → Branch policies** — the checklist is
authoritative.

Then prove them (the script's output ends with these commands): open a dummy PR,
confirm the required check appears, confirm "Complete" is blocked with 0
approvals, break a test and confirm the check goes red. Then abandon the PR.

---

## Step 12 — Verify the application is really running

The pipeline already does this for you (the `Verify_Dev` / `Verify_Prod` stages
run `ci/scripts/verify-deployment.sh`). To run the identical checks yourself:

**12.1 From the repository, pointed at a URL** (works on any machine with `curl`):

```bash
export PROBE_URL="https://app-tour-of-heroes-dev.<region>.azurecontainerapps.io"
export EXPECTED_VERSION="1.0.<RunId-that-was-deployed>"
bash ci/scripts/verify-deployment.sh
```

**12.2 Or let the script find the URL through `az`** (needs step 2's login):

```bash
export RESOURCE_GROUP="rg-frontier-tour-of-heroes"
export CONTAINER_APP_NAME="app-tour-of-heroes-dev"
export EXPECTED_VERSION="1.0.<RunId>"
bash ci/scripts/verify-deployment.sh
```

**12.3 If it fails, use plain curl to find out which check broke** — the three
checks the script makes, in order:

```bash
curl -sS -o /dev/null -w '%{http_code}\n' "$PROBE_URL/healthz"    # expects 200
curl -sS "$PROBE_URL/" | grep -o '<my-root>'                       # expects the app shell
curl -sS "$PROBE_URL/build-info.txt"                              # expects version=1.0.<RunId>
```

| Symptom | Meaning |
|---|---|
| `000` or connection refused | app not up yet, or ingress/FQDN wrong |
| 200 on `/healthz` but curl for `<my-root>` finds nothing | nginx is serving its default page — the built files didn't make it into the image (check the Dockerfile `COPY` step) |
| `Verify_*` fails with `served HTML did not contain the expected marker`, yet `/build-info.txt` already reports the tag you just deployed | the marker regex doesn't match this app's shell. This fork's root component is `<my-root>` (`src/app/app.component.ts`), not the Angular CLI default `<app-root>` — `job-verify.yml`'s `marker` default now accepts either; set it explicitly if your selector differs |
| `build-info.txt` reports an older version | the deployment didn't actually roll — look at `Deploy_*` logs, and Container Apps → Live view → Revisions |
| `build-info.txt` is 404 | old image without the file, or `RequireBuildInfo` handling — rebuild the image |

Tuning knobs (all optional env vars on that script): `HEALTH_PATH` (default
`/healthz`), `APP_PATH` (`/`), `BUILD_INFO_PATH` (`/build-info.txt`),
`MARKER` (`my-root|app-root`), `MAX_WAIT_SECONDS` (`180`), `RETRY_DELAY` (`10`),
`RequireBuildInfo` (`true`).

**12.4 To hand someone else the evidence** — if you want a reviewer or interviewer
to read the runs and logs for themselves instead of taking your word for it,
[Read-only reviewer access](#read-only-reviewer-access-to-the-live-project)
at the end of this file is the route, including the two switches a
personal-account organisation forces on you: the Entra B2B guest step and the
organisation's **External guest access** policy.

---

## Step 13 — Customising it for your own setup

Nearly everything is in **one** file: `ci/variables/common.yml`.

| Variable | Default | Notes |
|---|---|---|
| `acrName` | `frontieracrdev01` | must **equal** `acrName` in `infra/params.dev.json` and be globally unique |
| `resourceGroupName` | `rg-frontier-tour-of-heroes` | must equal what you deployed |
| `containerAppDevName` / `containerAppProdName` | `app-tour-of-heroes-dev` / `-prod` | must equal the names in `params.dev.json` |
| `azureServiceConnection` | `arm-frontier-tour-of-heroes` | must equal the service connection's name |
| `mainBranch` | `main` | the trigger branch used in docs and policy defaults |
| `imageRepository` | `tour-of-heroes` | folder *inside* the registry |
| `versionMajor` / `versionMinor` | `1` / `0` | tag is `major.minor.<RunId>` |
| `continueOnLintError` | `'true'` | `false` makes TSLint failures fail the build (flip it once the old rules are cleaned up) |
| `continueOnAuditError` | `'true'` | `false` fails the build on `npm audit` findings |
| `vmImage` | `ubuntu-22.04` | hosted agent — no self-hosted agent needed |

Code coverage is wired up: `PublishCodeCoverageResults@2` reads
`$(Build.ArtifactStagingDirectory)/coverage/cobertura.xml` (the template locates
the Cobertura file that Karma writes into `coverage/` and copies it there), and
JUnit XML results are published by `PublishTestResults@2`. One honest caveat from
the live runs: the publisher step goes green but imports nothing — Angular 6-era
Cobertura XML is not a shape that task's reader parses, so treat the coverage tab
as best-effort (converting the XML, or publishing the `coverage/` folder as an
artifact instead, is the fix if a reviewer wants real numbers). Setting
`failIfCoverageEmpty: true` on that task turns the empty report into a build
failure — which, given the caveat, means it fails today.

| Want to | Change |
|---|---|
| Deploy web/ZIP instead of a container | replace `Container_Image`/`Deploy_*` with an App Service Deploy task (the app is a static SPA, so it works) — the Docker approach was chosen because container apps are the current Azure recommendation and the pipeline is portable |
| Add the existing Protractor E2E tests (`e2e/`, `npm run e2e`) as a second job on a self-hosted agent with a browser | add a stage to `azure-pipelines-pr.yml`; the package deliberately does not run them (Angular 6 Protractor needs the deprecated `ts-node` loader) |
| Run nightly | add a `schedules:` cron trigger to `azure-pipelines.yml` |
| Gate deploys on a health check before shifting traffic | Container Apps canary revision + `az containerapp revision set-active` in `ci/scripts/deploy-containerapp.sh` |
| Use a private Build pool | change `vmImage` to your pool name in the templates (self-hosted Linux agents must have Docker and Chrome) |

**On Node 10.** Angular 6 / Angular CLI 6 / webpack 4 do not build on Node 17+
(`ERR_OSSL_EVP_UNSUPPORTED`). The pipeline installs Node `10.24.1` via
`NodeTool@0` and builds the image `FROM node:10.24.1`. That version is EOL. The
long-term fix is upgrading the application (`ng update`), then changing two
numbers: `nodeVersion` in `ci/templates/job-node-build.yml` and the `FROM` line
in `docker/Dockerfile`.

**Versioning strategy in one paragraph.** `versionMajor.versionMinor.$Build.BuildId`
(produced by `ci/templates/job-node-build.yml`) is the image tag; `latest` is
only ever pushed from `main`, so the two are equivalent; the immutable tag is
recorded on the build, in the release record and in `/build-info.txt` served by
the running app. Deploying prod reuses the identical tag. Rollback = re-run the
deploy with an older tag.

---

## Step 14 — Tear it down

```bash
az group delete --name rg-frontier-tour-of-heroes --yes --no-wait
```

Then in Azure DevOps: **Pipelines → each pipeline → ⋯ → Delete** (and **Repos →
Branches → main → Branch policies** → remove the policies if you kept the repo).
Revoke the PAT: **User settings → Personal access tokens → ⋯ → Revoke**.
Delete the service principal in Entra ID if you created one for this.

---

## Troubleshooting

| Error / symptom | Cause and fix |
|---|---|
| `az pipelines`/`az repos`: `TF400813`, `VS402582`, or walls of `TeamFoundation` XML | you did not run step 3.1–3.2, or the PAT env var isn't set in *this* terminal |
| `az devops login`: `A generic error occurred` | expired/scope-limited PAT — mint a new one with the scopes in step 3.1 |
| `az pipelines create`: `Could not automatically queue…` / name collisions | use a unique `--name`; `az pipelines list` to see what exists |
| Pipeline creation fails: "YAML file not found" | you pushed the files to `master` but ran `az pipelines create --branch-name main` (step 5.3 not done?) |
| `Unable to retrieve configuration… YAML validation failed` | a typo in the YAML — click **Issues** in the editor; often a mis-indented `- task:` |
| `GetAuthorsListForResource` / `Object of type 'NoneType' is not iterable` in `Prepare variables` | you set `continueOnLintError` to `True` — Azure Pipelines booleans are lowercase `true`/`false`; keep the quotes as in `ci/variables/common.yml` |
| `StageContainerName must be specified` in `Container_Image` | `ACR_REPOSITORY` unset/mispelled — check `imageRepository` in `common.yml` |
| `denied: requested access to the resource is denied` on `docker push` | the service connection's principal lacks **AcrPush** on the registry (step 5.4) |
| Bicep fails: `NetworkRuleNotSupported … not supported for the SKU Basic` | an old copy of `infra/main.bicep` set a `networkRuleSet` stub on the registry — network rules are Premium-only and even a redundant `defaultAction: Allow` is rejected on Basic. Current template omits it; if you re-added one, set `acrSku` to `Premium` or delete the block |
| `Failed to provision revision … Error details: Operation expired` (both Container Apps, deployment runs ~20 min before failing) | the ingress `targetPort` pointed at a port the running image doesn't listen on — probes never pass and revision provisioning times out. The `targetPort` is **immutable** after the app exists, so the template now seeds with `nginxinc/nginx-unprivileged` and `seedTargetPort=8080`, the same port the app image listens on, and the pipeline only swaps the image. If your apps were created under the old hello-world-on-80 design: `az containerapp delete` both apps and re-run the deployment — it recreates them on 8080 in ~3 min. Tip: add `--no-wait` to `az deployment group create` so you learn the outcome from the portal Deployments blade instead of a 20-minute blocking terminal |
| `ERROR: unrecognized arguments: --ingress-target-port` in `az containerapp update` | there is no CLI flag to move an ingress target port at deploy time — it is fixed at app creation, which is why `deploy-containerapp.sh` passes no port argument and the Bicep seed already pins 8080. Seeing this means you are running an old copy of the script |
| Deploy fails with `revision <app>--000000N ended in runningState=ActivationFailed`, replica state `CrashLoopBackOff`, `restartCount` climbing (Azure reports it as `Deployment Progress Deadline Exceeded. 0/1 replicas ready`) | the container starts and dies immediately — for this image, nginx refused to parse its config. Two traps in `docker/nginx.conf`: nginx's config tokenizer ends a directive at a bare `{`/`}`, so a `location` regex that uses a quantifier must be **quoted** (`location ~* "\.[0-9a-f]{16,}\.(js|css|html)$"` — unquoted, nginx fails with `[emerg] unknown directive "16,}\.(js|css|html)$"`); and a lone `{` that isn't a valid quantifier (`/\.{`) is not "one or more dots" but a **literal brace**, so the location silently matches nothing. Reproduce in seconds: `docker run --rm -v "$PWD/docker/nginx.conf:/etc/nginx/conf.d/default.conf:ro" nginxinc/nginx-unprivileged:stable-alpine nginx -t`. The `docker/Dockerfile` now runs `nginx -t` as a build step, so a config mistake fails the image build in seconds instead of the deployment minutes later |
| Deploy waits out the whole `WAIT_SECONDS` and reports `no revision reported Healthy+Running (last provisioningState=Succeeded)` **while the portal shows the app serving traffic** | the old script polled `[?properties.active].[properties.ready]` and `properties.ready` no longer exists in the revision payload, so that query is permanently blank and no app can ever pass it. Poll `properties.healthState` + `properties.runningState` instead; and scope the check to the revision this deploy created (the script snapshots revision names *before* `az update`) — the previous revision stays `Healthy`/`Running` for a while and would otherwise make a dead new revision look green |
| Same `Operation expired`, but for ONE app, and afterwards `az resource list` shows it *Succeeded* while its URL 404s | ARM's ~10-minute write timeout expired while the provider finished the revision *late* — the deployment record says Failed but the resource exists; the app's data plane can still be half-reconciled (404 at the ingress). Don't nurse it: `az containerapp delete -n <app> --yes` and re-run the deployment — the template recreates it clean in ~3 min and every other resource is a no-op. That's Infrastructure as Code behaving as designed |
| `RoleDefinitionDoesNotExist` on the AcrPull role assignment | wrong built-in role GUID — look the live one up: `az role definition list --query "[?roleName=='AcrPull'].id" -o tsv` (AcrPull is `7f951dda-4ed3-4680-a7ca-43fe172d538d`) |
| `docker build` fails: `npm ci` errors `EINTEGRITY` / `No matching version` for `node-sass` | Node version not pinned — confirm `NodeTool@0` step and `node:10.24.1` in `docker/Dockerfile` |
| Karma: `Cannot start Chrome` / `No binary for ChromeHeadless` | the run must use `ci/karma/karma.ci.conf.js` (which defines the `ChromeHeadlessNoSandbox` launcher), not the app's root `karma.conf.js`. Inside the **Run unit tests in headless Chrome (with code coverage)** step of the `CI / Build & Test` job, `node ci/scripts/prepare-karma-ci.js` repoints `angular.json` at it — check that step's log for what it rewrote |
| Karma: `Executed 0 of 0 ERROR` then `npm ERR! Test failed` (webpack itself compiled fine) | the Angular app has **no `*.spec.ts` files** — the classic Tour of Heroes fork ships without unit tests, `require.context` finds zero specs, and `ng test` treats the empty suite as a failure. Give the stage something real to run: `src/app/hero.service.spec.ts` and `src/app/hero-search.service.spec.ts` were added to the app repo for exactly this reason (pure `HttpClientTestingModule` tests, no backend needed) |
| Unit tests hang and never finish | `--no-watch` (i.e. `singleRun: true`) wasn't applied — see the same prepare step |
| `npm ci` with `--legacy-peer-deps` error under npm 6 | `ci/templates/job-node-build.yml` only passes it when `npm --version` major ≥ 7 — if you edited that condition, put it back |
| Build fails, and `node --version` output is in the log only | that step logs its version so you can match the pipeline's Node version against what you expect, to make Node version mismatch easy to spot |
| `az containerapp update`: `ResourceNotFound` | container app name / resource group mismatch with `common.yml` |
| Deploy "succeeds" but `Wait for a ready replica` times out with **No active revisions** | the registry credentials are wrong: confirm the identity created by the Bicep file has **AcrPull** and the app's `image` really points at your registry |
| `Deploy_Prod` stuck in **Waiting** | expected: you need an approver on the `prod` environment (step 10) |
| `Verify_*` fails `build-info` mismatch | the app is still serving the old image (rollout not finished) or the deploy targeted a different app — see step 12.3's three-step curl test |
| `az …`: `'X' is misspelled or not recognized by the system` | that sub-group doesn't exist in the extension — check `az <group> --help`; e.g. branches are refs: `az repos ref list --filter heads/`, not `az repos branch list` |
| `az pipelines create`: `unrecognized arguments: --skip-initial-run` | flag-name drift — this extension's flag is `--skip-first-run` (alias `--skip-run`); `az pipelines create --help` lists the names your version accepts |
| `--project must be specified` | step 4 set only the organisation — `az devops configure --defaults organization=…,project=tour-of-heroes` (or pass `-p tour-of-heroes` on the one command) |
| `Could not queue`: `Unexpected value 'id'` (azure-pipelines.yml, several lines) | stage-level `id:` properties — not accepted by the validator; stage names are already unique and `dependsOn`/`$[ dependencies.<Stage>.outputs… ]` reference them by name, so just delete the `id:` lines |
| `Could not queue`: `Unexpected value 'environment'` (ci/templates/job-deploy.yml or job-verify.yml) | `environment:` is only valid on a `deployment:` job, never on a plain `job:` — the templates use `- deployment:` with a `strategy: runOnce:` wrapper (behaves like a normal sequential job). The CLI and the Run dialog both hide this message; only the REST queue response shows it |
| `az pipelines run`: `Could not queue the build because there were validation errors or warnings` | the CLI hides the reason — see it in the browser (Pipelines → the pipeline → **Run pipeline** shows the message inline; the editor shows **Issues**). Most common: the `dev`/`prod` **Environments** don't exist yet (step 8.4); other candidates: a service connection the YAML names that doesn't exist, or a template path missing from the branch |
| `az repos policy … create` fails with `Unrecognized arguments` | the azure-devops extension changed flag names — `az repos policy <type> create --help`, or set that one policy in the console (step 11 prints the path). Current names (extension 1.0.12): the build policy sub-group is `policy build` (not `policy build-validation`), every `create` takes explicit `--enabled true --blocking true`, and only `policy build` accepts `--path-filter` |
| `##[error]'imageTag' was not supplied to this stage` in `Validate image tag` (even though `Build and unit test` succeeded) | cross-stage output-variable wiring: as a stage **variable** it must be `$[ stageDependencies.<Stage>.<jobId>.outputs['<step>.<var>'] ]` — the shorter `dependencies.<Stage>.outputs[...]` form is only valid inside `condition:`/`dependsOn` expressions and expands to *empty* as a variable. Give every consuming stage an explicit `dependsOn` entry for `Build_Test` too |
| `Validate image tag` fails with "was not supplied" **while its own log line prints the correct tag** | the guard script compared the tag against the literal macro text `$(imageTag)` — Azure Pipelines expands macros *before* the shell runs, so a correctly supplied value matches its own failure pattern. Never embed macro text in script comparisons; test for empty, then validate the Docker-tag regex |
| A later step still ran after an earlier step in the same job failed | an explicit `condition: ${{ parameters.pushImage }}` **replaces** the implicit `succeeded()` — write `condition: and(succeeded(), ${{ parameters.pushImage }})` |
| A stage sits **Not started** with *"The agent request is not running because all potential agents are running other requests. Current position in queue: 1"* | the free Microsoft-hosted tier gives you **one** parallel job, so nothing runs twice at once — and every push to `main` auto-queues a run *in addition to* any you started with `az pipelines run`, so your manual run is often queued behind its own `batchedCI` twin. Check `az pipelines runs list --top 10` (or the REST `builds?$top=10`), look at `reason` (`batchedCI` = the push trigger) and cancel the duplicates: `az pipelines runs cancel --id <run-id>`. Then the waiting job gets the agent within a minute or two. Do not read this as a hung approval gate: an approval would say *Waiting for approval* and show **Approve** |
| Branch policy created but never runs a pipeline | build validation points at the wrong pipeline definition (step 11) or the pipeline's YAML `pr:` block doesn't include `main` |
| PR Validation run fails instantly: `/azure-pipelines-pr.yml (Line: 30, Col: 3): Unexpected value` (the quoted token may be nonsense, e.g. the run number) | the service rejects the whole YAML at load time — here the `pr:` key was `draft:`, but the documented key is **`drafts`** (yaml-schema/pr). A run that dies at YAML load never uses the YAML `name:` format, which is why the failed run was numbered with the bare default (`19`) — a useful tell. Only the *first* PR ever triggers this: until a PR exists, nobody has asked the service to parse the PR pipeline |
| Container App restarts then reports `ImagePullBackOff` | the image tag was deleted from ACR, or ACR firewall; the identity needs AcrPull |
| An external reviewer is a correct Entra B2B guest (`externalUserState=Accepted`), has an access level in **Org settings → Users**, and sits in the project's groups — yet the project is simply absent for them, and `https://dev.azure.com/{org}` shows the org with a spinner that never resolves. The org entry is marked **(Member)**, so the identity is right | **`909091` — "guest users are not allowed to access this organization."** Azure DevOps blocks every request from an external guest at the front door: **Org settings → Security → Policies → "External guest access" → On**. Nothing upstream fails — Entra's `allowInvitesFrom` can already be `everyone`, the invite succeeds, the group add succeeds — and the portal never shows the code; you only see it by hovering the browser's error strip. Confirm with a call that returns a real code instead of a spinner, as that user: `dev.azure.com/{org}/{project}/_apis/project/<project-id>?api-version=7.1` (403 before the flip, JSON after). Two dead ends worth skipping: the retired "Limit user visibility and collaboration to specific projects" preview is no longer in that page, and changing the access level (Basic ↔ Stakeholder) changes nothing while this policy is off. Note the invite flow's own group default is **Contributors**, so once access works, remove them from it and leave **Readers** |
| Pipeline works, but the running app is stale | check the tag in **Container Apps → Settings → Container** matches the tag in the ACR repository and the deploy stage's log line "Deploying" |

---

## What I could not verify in this environment

Honesty about what was and wasn't checked, so you know where to be careful:

| Verified | How |
|---|---|
| `infra/main.bicep` compiles | `bicep build` exits 0 with no diagnostics (Bicep 0.49). `params.dev.json` keys were diffed against the declared parameters |
| Bicep has no decimal `number` type for parameters | so CPU is declared as a **string** parameter (`containerCpuRaw`, `@allowed` values `"0.25"`/`"0.5"`/`"1"`/`"2"`) and converted with `json()` inside the template. Passing a bare decimal such as `0.5` is rejected at compile time |
| Every shell script parses | `bash -n` clean on all five (`deploy-infra.sh`, `create-branch-policies.sh`, `build-and-push-image.sh`, `deploy-containerapp.sh`, `verify-deployment.sh`) |
| Every JS file parses | `node --check` clean on all three (`ci/scripts/prepare-karma-ci.js`, `ci/scripts/report-audit.js`, `ci/karma/karma.ci.conf.js`) |
| YAML files are structurally consistent | checked with a purpose-written Node validator (no YAML parser could be installed on this machine). It checks: no tab indentation; balanced quotes; every `${{ … }}` and `$[ … ]` expression closed; every `parameters.<name>` used in a template is declared in that template; every `template:`/`scriptPath:`/`filePath:` reference resolves to a file that exists in this folder; every `$[ dependencies.<stage> …]` names a stage that exists in the same pipeline. All 7 YAML files pass with 0 findings |
| …and what that check does **not** cover | it is not a full YAML parser: it does not detect duplicate mapping keys, does not type-check values, and cannot validate semantics that Azure Pipelines itself defines. The Azure DevOps YAML editor still runs the authoritative validation when you save (step 8 lets you open either file in it **without** saving; the first run in step 9 is the real test) |
| Requirement coverage | every mandatory bullet maps to a named stage/job/step — table below |
| End-to-end pipeline run | executed live against a real org and subscription: the CI-CD pipeline ran green from build/test through image push, dev deploy + verify, prod deploy + verify. The Troubleshooting table above records every fix that was needed to get there |
| Environment approval gate (step 10) | enabled on the `prod` environment in the portal (approvals can't be scripted with the CLI extension), then watched live: the run paused **twice** — once before `Deploy_Prod`, once before `Verify_Prod` — each needing an explicit **Approve**, after which both stages and the whole run went green |
| Branch policies enforced live | the five policies from step 11 were confirmed on a throwaway PR: the PR Validation check auto-queued via build validation, and merge was blocked by reviewer-count / work-item / merge-strategy evaluations until each was satisfied |
| `az repos policy` flags as executed | `scripts/create-branch-policies.sh` was run live against the azure-devops CLI extension 1.0.12: all five policies created. The extension renamed several subcommands and flags versus older documentation (e.g. `policy build`, not `policy build-validation`); the script matches 1.0.12 |
| `docker build` | the image builds locally and in the pipeline (the `RUN nginx -t` step catches config mistakes at build time); it is pushed to ACR by the CI stage and both Container Apps run on it |

| Not verified | Why | Consequence |
|---|---|---|
| Karma shim on Angular 6 CLI exactly | no Angular 6 install available | `prepare-karma-ci.js` appends a custom launcher with a presence probe (it fails loudly rather than silently if the source file shape changed); `karma.ci.conf.js` is the documented alternative for the same job |

---

## Requirements traceability

Every bullet in the brief, where the package satisfies it, and — where it was
observed — what the live run showed. Stage names are the ones in
`azure-pipelines.yml`; job-step names are in quotes.

### Mandatory - source control

| Brief | Where it is satisfied | Observed live |
|---|---|---|
| Create a new Azure DevOps project | step 5.1 (`az devops project create`) | project created in the demo org |
| Import the Angular app into an Azure DevOps Git repo | steps 5.2–5.3 (`az repos import create`, then `master` → `main`) | imported from `johnpapa/angular-tour-of-heroes` with full history |
| Configure branching and commit practices | `docs/branching-and-commits.md` (the convention) + step 11 (the enforcement) | five branch policies on `main`, proven on a throwaway PR: merge blocked by reviewer-count / work-item / merge-strategy evaluations, unblocked as each was satisfied |

### Mandatory - CI/CD pipeline

| Brief | Where it is satisfied |
|---|---|
| Triggers automatically on code changes | `trigger: batch` on `main`/`master` at the top of `azure-pipelines.yml` (push runs observed, including a `batchedCI` pair) |
| Restores project dependencies | `Build_Test` → `ci/templates/job-node-build.yml`: "Use pinned Node.js", "Cache npm downloads (keyed on package-lock.json)", "Restore npm dependencies" (`npm ci`) |
| Builds the Angular application | same job: "Build the application (`ng build --prod`)" |
| Runs unit tests | same job: "Run unit tests in headless Chrome (with code coverage)" (Karma + the `ChromeHeadlessCI` launcher from `ci/scripts/prepare-karma-ci.js`), then `PublishTestResults@2` |
| Publishes build artifacts | same job: "Publish application artifact (`drop`)" — the built SPA with `index.html` at the artifact root — and "Publish build info artifact (`build-info`)", the `build-info.txt` the verify stage reads |
| Builds a Docker image | `Container_Image` → `docker/Dockerfile` (multi-stage: `node:10.24.1` build stage → `nginxinc/nginx-unprivileged` runtime, with a `RUN nginx -t` config guard) |
| Pushes the image to a container registry | same stage: "Build and push image to ACR" runs `ci/scripts/build-and-push-image.sh` under `AzureCLI@2` (`az acr login` + push); the identity gets `AcrPush` from the Bicep in step 6 |
| Deploys to a target environment | `Deploy_Dev` / `Deploy_Prod` → `ci/templates/job-deploy.yml` → `ci/scripts/deploy-containerapp.sh` (`az containerapp update --image …` against the two Container Apps from step 6) |
| Uses versioned container images | "Compute image version (major.minor.buildId)" in `Build_Test` produces `1.0.<buildId>-<shortsha>` once, and stage output variables hand that same tag to the image, deploy and verify stages; `latest` is only published by the main pipeline, and ACR tags are immutable, so redeploying an old tag is the rollback |
| Verifies the app runs after deployment | `Verify_Dev` / `Verify_Prod` → `ci/scripts/verify-deployment.sh`: the Container App revision is healthy and running, `/healthz` answers 200, the served HTML contains the app marker, and `/build-info.txt` reports exactly the version and commit that run built |

All ten ran green end to end on a real organisation and subscription — run
`1.0.21-2a35609b5e52` is the reference run. The Verified table in
[What I could not verify in this environment](#what-i-could-not-verify-in-this-environment)
records what was watched at each step.

### Optional enhancements

| Enhancement from the brief | Status | Where |
|---|---|---|
| Artifact versioning strategy | yes | one version computed per run (`major.minor.buildId-<shortsha>`), used as the image tag, recorded in `build-info.txt`, and cut as a git tag `1.0.<buildId>`; prod always reuses the digest dev tested |
| Pull Request validation | yes | `azure-pipelines-pr.yml` as a second definition (step 8.3): build, lint, tests, and a Docker build with no push; wired to PRs by the build-validation policy (step 11) and observed auto-queuing on a PR |
| Linting and static code analysis | yes | "Lint (tslint via `ng lint`)" in `Build_Test` (advisory unless `continueOnLintError=false`) |
| Dependency vulnerability scanning | yes | "Dependency vulnerability scan (`npm audit`)" in `Build_Test`, summarised by `ci/scripts/report-audit.js` (report in the step log; advisory unless `continueOnAuditError=false`) |
| Infrastructure as Code | yes | `infra/main.bicep` + `infra/params.dev.json` + `scripts/deploy-infra.sh` (steps 6–7): ACR, Container Apps environment, both apps, their managed identities and the registry pull/role assignments |
| Multi-environment deployments | yes | `dev` and `prod` Container Apps created from one template, same image promoted dev → prod |
| Code coverage reporting | partial | Karma writes Cobertura into `coverage/` and `PublishCodeCoverageResults@2` runs green, but on the live runs the publisher imported nothing — Angular 6-era Cobertura XML is not a shape the v2 reader parses. Step 13 shows the `failIfCoverageEmpty: true` knob to make an empty report loud |
| E2E test preparation or execution | not done | deliberate: the app's Protractor suite (`e2e/`, `npm run e2e`) needs a browser plus the deprecated `ts-node` loader on Angular 6. Step 13 lists it as the natural next job; nothing in this package pretends to run it |

### Extras beyond the brief

Things that were not on the brief but are part of the package:

| Extra | Where |
|---|---|
| Human approval before production | `prod` environment + approvals (step 10) — verified live: a run paused twice, once before `Deploy_Prod` and once before `Verify_Prod` |
| Secrets kept out of the image | build-time config only; runtime settings arrive as Container App environment variables, and `nginx.conf` denies `/.env` (step 12 proves the 404) |
| Deploy-readiness that cannot pass on a stale revision | `ci/scripts/deploy-containerapp.sh` snapshots the revision names before updating and judges only the revision it created |
| Failure playbook | the Troubleshooting table above, every row from the live bring-up |
| Read-only reviewer access to the live project | an external reviewer was given view-only access to the runs and logs described in this readme, and uses it. Because the organisation is bound to a personal `*.onmicrosoft.com` directory, the Azure DevOps invite button cannot create an outside identity, so the person is first made a **Microsoft Entra B2B guest** (Entra admin center → External identities → New guest user), the organisation's **External guest access** policy is turned on (Org settings → Security → Policies — without it every request from the guest fails with `909091`, see Troubleshooting), and they are then invited at **Basic** access and added to the project's built-in **Readers** group (Project settings → Permissions → Readers → Members). Readers can open runs, logs and artifacts but cannot queue or cancel runs, edit pipeline definitions or variables, vote on pull requests, or approve the production gate; the invite flow's group default is **Contributors**, which is full write access on the project, so remove it |
