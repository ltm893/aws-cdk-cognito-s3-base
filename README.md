# aws-cdk-cognito-s3-base

A forkable AWS CDK base stack providing Cognito auth + S3 storage. Deploy it once, then deploy any number of standalone add-on apps that share the same auth and storage layer.

## Repo family

Each repo is separate. They share an AWS account through config files and outputs JSON. Deploy this base first, then any add-on.

### Roles

| Repo | Kind | Role |
|------|------|------|
| [aws-cdk-cognito-s3-base](https://github.com/ltm893/aws-cdk-cognito-s3-base) | Base | Cognito and S3. Deploy this first. |
| [aws-cdk-dropbox](https://github.com/ltm893/aws-cdk-dropbox) | CDK add-on | Private files and public slideshow albums |
| [aws-cdk-calendar](https://github.com/ltm893/aws-cdk-calendar) | CDK add-on | Calendar API |
| [aws-cdk-pdf-search](https://github.com/ltm893/aws-cdk-pdf-search) | CDK add-on | Ancestry OCR search |
| [aws-cdk-video-convert](https://github.com/ltm893/aws-cdk-video-convert) | CDK add-on | DVD ingest, clip, and combine. Needs the Dropbox add-on. Users open the MP4 from the Dropbox file list |
| [mileage-expense-tracker](https://github.com/ltm893/mileage-expense-tracker) | iOS + CDK | Mileage and expenses. Can share this user pool |
| [amplify-web-app](https://github.com/ltm893/amplify-web-app) | Amplify frontend | Generic website template |
| [ios-music-player](https://github.com/ltm893/ios-music-player) | iOS | Plays files from the Dropbox API |

### Handoff

Each backend `deploy.sh` writes an outputs JSON with the pool id, client id, and API URL. Websites and iOS apps are pointed at those values.

[amplify-web-app](https://github.com/ltm893/amplify-web-app) turns Amplify branch environment variables into `frontend/dliv_outputs.json` when that branch builds. [ios-music-player](https://github.com/ltm893/ios-music-player) reads a local `dliv_outputs.json`. [mileage-expense-tracker](https://github.com/ltm893/mileage-expense-tracker) reads `met_outputs.json`.

#### How iOS apps connect

Both apps load Cognito ids from a bundled JSON file at runtime. Working examples: [ios-music-player](https://github.com/ltm893/ios-music-player) and [mileage-expense-tracker](https://github.com/ltm893/mileage-expense-tracker).

[ios-music-player](https://github.com/ltm893/ios-music-player) reads `dliv_outputs.json`:

```json
{
  "aws_region": "us-east-1",
  "auth": {
    "user_pool_id": "us-east-1_XXXXXXXXX",
    "user_pool_client_id": "xxxxxxxxxxxxxxxxxxxxxxxxxx"
  }
}
```

[mileage-expense-tracker](https://github.com/ltm893/mileage-expense-tracker) reads `met_outputs.json`:

```json
{
  "api": {
    "aws_region": "us-east-1"
  },
  "auth": {
    "user_pool_id": "us-east-1_XXXXXXXXX",
    "user_pool_client_id": "xxxxxxxxxxxxxxxxxxxxxxxxxx"
  }
}
```

### Branches

Each repo has its own `dev` and `main`. Which API a page calls is the environment variable on that Amplify branch. A merge inside an add-on leaves the site and those variables as they are.

### Deploy

Amplify hosts the website template. Backends deploy with `deploy.sh`. The sites use raw Cognito SRP.

## What this deploys

```
CognitoS3BaseStack-{id}
├── Cognito User Pool        — invite-only auth, email sign-in
├── Cognito groups           — admin and user
├── Cognito App Client       — for mobile apps
├── Cognito Identity Pool    — temporary AWS credentials
├── S3 {id}-public           — publicly readable bucket
├── S3 {id}-private          — authenticated users only
└── IAM authenticated role   — scoped S3 access for Identity Pool
```

All resource names are prefixed with your `id` — deploy multiple instances on the same AWS account without collision.

## How the add-on pattern works

```mermaid
flowchart TD
    subgraph Base["Base Stack (aws-cdk-cognito-s3-base)"]
        Cognito["Amazon Cognito<br/>(User Pool, Client, admin / user groups)"]
        S3["Amazon S3<br/>(Shared Bucket & CORS)"]
        IAM["IAM authenticated role<br/>(Identity Pool)"]
        Outputs["base_outputs.json<br/>(Pool IDs, Bucket Name, Region)"]

        Cognito --> Outputs
        S3 --> Outputs
        IAM --> Outputs
    end

    subgraph AddOns["Modular Add-On Stacks"]
        Web["Web / Amplify Apps<br/>(amplify-web-app)"]
        iOS["iOS Apps<br/>(ios-music-player, mileage-expense-tracker)"]
        APIs["Backend APIs<br/>(aws-cdk-dropbox, aws-cdk-calendar,<br/>aws-cdk-pdf-search, aws-cdk-video-convert,<br/>mileage-expense-tracker)"]
    end

    Outputs -->|Imports via env/config| Web
    Outputs -->|Imports via env/config| iOS
    Outputs -->|Imports via env/config| APIs
```

```
1. Fork + deploy aws-cdk-cognito-s3-base
        ↓ writes base_outputs.json

2. Deploy add-ons (aws-cdk-dropbox, aws-cdk-calendar, and optionally aws-cdk-pdf-search). aws-cdk-video-convert needs aws-cdk-dropbox first
        ↓ id comes from base/bin/config.ts when the add-on config omits it
        ↓ copy the user pool id and bucket names from base_outputs.json into that add-on's config.ts
        ↓ calendar table defaults to {id}-calendar and createTable defaults to true
        ↓ each writes its own outputs JSON

3. Point a website or iOS app at those outputs
        amplify-web-app → Amplify env vars
        ios-music-player / mileage-expense-tracker → dliv_outputs.json / met_outputs.json
```

## Prerequisites

- An AWS administrator account, with access keys installed (`aws configure`)
- CDK bootstrapped once in that account and region (below)
- Node.js 20+

## Bootstrap CDK

Do this once for the AWS account and region before the first `deploy.sh` or `./scripts/build-site.sh` deploy. The region is `awsRegion` in `base/bin/config.ts`. Later add-ons in that same account and region reuse this bootstrap.

```bash
aws sts get-caller-identity
cd base
npm install
npx cdk bootstrap aws://ACCOUNT/REGION
```

`ACCOUNT` is the account number from `aws sts get-caller-identity`. For account `123456789012` in `us-east-1`:

```bash
npx cdk bootstrap aws://123456789012/us-east-1
```

CDK creates a stack named `CDKToolkit` in that region. That stack holds the bucket and roles used by later deploys. AWS guide: [Bootstrapping](https://docs.aws.amazon.com/cdk/v2/guide/bootstrapping.html).

## Quick start

```bash
# 1. Fork + clone
git clone https://github.com/ltm893/aws-cdk-cognito-s3-base.git
cd aws-cdk-cognito-s3-base

# 2. Set up config
cp base/bin/config.example.ts base/bin/config.ts
# Edit config.ts — set a unique id, your region, and email
# Example:
#   id:        "johndoe"         ← must be globally unique (used in S3 bucket names)
#   awsRegion: "us-east-1"
#   fromEmail: "you@example.com" ← must be verified in AWS SES

# 3. Deploy
cd base
chmod +x scripts/deploy.sh
./scripts/deploy.sh
# → creates CognitoS3BaseStack-{id}
# → writes base_outputs.json at repo root
```

The deploy script shows a summary of exactly what will be created before asking for confirmation.

## Build your site

```bash
./scripts/build-site.sh
```

The script asks for an id. From a template checkout, that id is the folder `~/Dev/projects/<id>/` and the `id` in `base/bin/config.ts`. If this clone already has a real id in `base/bin/config.ts`, press enter to keep that site. Add-ons then go in the folder next to this repo. The user pool is `<id>-app-users`. The buckets are `<id>-public` and `<id>-private`. Those bucket names must be unused for a new site, because S3 bucket names are unique across all AWS accounts. Buckets already owned by this site are kept. The script clones this repo’s `dev` branch into a new site folder. The git directory is `aws-cdk-cognito-s3-base`. An existing `cognito-s3-stack-893` checkout in that folder is reused. Dropbox is cloned as `aws-cdk-dropbox`. An existing `dropbox-893` checkout is reused. Calendar is cloned as `aws-cdk-calendar`. An existing `calendar-893` checkout is reused. PDF search is cloned as `aws-cdk-pdf-search`. An existing `pdf-search-893` checkout is reused. Video convert is cloned as `aws-cdk-video-convert`. An existing `video-convert-893` checkout is reused. A deploy needs an AWS administrator account with keys installed (`aws configure`). The script stops that deploy when the keys are missing. Bootstrap that account and region once first. See [Bootstrap CDK](#bootstrap-cdk).

It asks whether to deploy the base stack. `base/scripts/deploy.sh` asks again and lists the resources before it creates them.

The menu then clones one add-on at a time: Dropbox, calendar, PDF search, or video convert. After that `config.ts` is written, it asks whether to deploy that stack. The pool id and bucket names are copied from `base_outputs.json`. Until that file exists, the add-on deploy is skipped. Video convert is refused until `aws-cdk-dropbox` is in that folder. Finished MP4s open from the Dropbox file list. Its deploy also stops unless local Docker is running, because the Fargate image is built on this machine. PDF search does not need Dropbox. Choosing it sets `docsBucket` to `{id}-pdf-docs` and creates that bucket when it is missing. Archive boxes load there. Dropbox lists `{id}-private`. Choose **5** when you are done. Run the script again with the same id to add another add-on. `dliv-web` is not cloned.

`scripts/build-site.test.sh` answers those prompts against a temporary folder. It does not call AWS.

## Check or remove a site

```bash
./scripts/validate-site.sh
./scripts/destroy-site.sh
```

Both read `id` and `awsRegion` from `base/bin/config.ts`. Validate prints the stacks, buckets, tables, user pool, APIs, and the video-convert cluster for that id. It exits 1 when a stack is failed or rolling back.

Destroy deletes the add-on stacks first and the base stack last, then the retained buckets, tables, user pool, and leftover API, cluster, and log group. CloudFormation keeps those buckets, tables, and the user pool after the stack is gone, so the script removes them itself. Type the site id to confirm. `CDKToolkit` and any Amplify app stay. The live ids `dliv`, `apps-893`, `met893`, `dropbox893`, and `calendar893` are refused.

`scripts/site-aws.test.sh` runs both scripts against a fake AWS CLI.

## Host the site on Amplify

```bash
./scripts/setup-amplify.sh
```

Run this from the site's `aws-cdk-cognito-s3-base` after Dropbox has written `dropbox_outputs.json`. The script creates an Amplify Hosting app named after the site id and sets the branch environment variables from the outputs files. `USER_POOL_CLIENT_ID` is the Dropbox client. Calendar, PDF search, and video convert URLs are added when those outputs files exist.

A GitHub personal access token with `repo` scope connects `https://github.com/ltm893/amplify-web-app` and starts the `dev` build. Press enter at the token prompt to skip that, and the script prints the Amplify console steps to connect the repository. The build spec stays `amplify.yml`. Do not point the app at `dliv-web`. Add a custom domain in the console only after the Amplify URL loads.

`scripts/setup-amplify.test.sh` answers those prompts against a fake AWS CLI.

The pool does not allow self sign-up. Create the one sign-in user with:

```bash
./scripts/create-user.sh
```

It reads the pool id from `dropbox_outputs.json`. The password needs 8 or more characters, with upper, lower, a number, and a symbol. If that email already exists, the script sets the permanent password on it. The script then puts the account in the Cognito `user` group, unless that account is already `admin`.

After the base stack is deployed, put existing accounts that have no group into `user`, then make at least one operator an admin:

```bash
./scripts/assign-role.sh --backfill
./scripts/assign-role.sh
```

`assign-role.sh` reads the pool id from `dropbox_outputs.json`, or from `base_outputs.json` when Dropbox is not deployed yet. A person is in `admin` or `user`, not both. These groups are labels on the Cognito account. APIs still allow any signed-in user.

## Password reset email

Self sign-up is off, so the pool verification template is the forgot-password code. The subject is `Your DLIV password reset code`. The body is `Your code is a DLIV password reset code: {####}` with no period after the code. `{####}` has to stay in the body. The invite email is separate and still says `Your temporary password is`. `scripts/reset-email.test.sh` checks both sentences.

The live message stays on Cognito's default wording until `base/scripts/deploy.sh` updates the existing pool. An Amplify rebuild does not change this email.

## Pull request tests

```bash
./scripts/setup-workflows.sh
```

Writes `.github/workflows/test.yml` for the family repos that do not have one: this repo, Dropbox, calendar, mileage, and the music player. `amplify-web-app`, `aws-cdk-pdf-search`, `dliv-web`, and `aws-cdk-video-convert` already have a workflow, and the script leaves those files in place. It does not commit or push. Commit and push `dev` in each repo that received a file. The check appears on the next pull request. GitHub does not require that check before a merge.

These clones also run their test command before `git push`. Install the hook once with `bash scripts/install-git-hooks.sh`. Repos whose tests are `npm test` use Node 20, because Node 25 does not run `node --test` on a directory. `SKIP_TESTS=1 git push` skips the check. `dliv-web` also runs the tests in Cursor before a pull request is opened or merged. The music player and mileage tracker do not have this local hook. Their tests need an iPhone simulator and still run on GitHub.

## Config reference

```ts
export const config = {
  id:           "your-id-here",   // lowercase, hyphens ok — drives all resource names
  awsRegion:    "us-east-1",
  userPoolName: "your-id-here-app-users",
  fromEmail:    "noreply@yourdomain.com",
};
```

## base_outputs.json

Written to the repo root by `deploy.sh`. Gitignored — never committed. Dropbox, calendar, PDF search, and video convert copy the pool id and bucket names from this file into their own `config.ts`. Their `id` comes from `base/bin/config.ts` when they omit it. The mileage tracker reads this file through `BASE_OUTPUTS_PATH`.

`auth.user_pool_client_id` here is `{id}-app-client`. The website does not use it. After `aws-cdk-dropbox` deploys, the website takes `USER_POOL_CLIENT_ID` from `auth.user_pool_client_id` in `dropbox_outputs.json` (`{id}-dropbox-client`). The pool id in both files is the same pool.

```json
{
  "version": "1",
  "aws_region": "us-east-1",
  "auth": {
    "user_pool_id":        "us-east-1_XXXXXXXXX",
    "user_pool_client_id": "...",
    "user_pool_provider":  "...",
    "identity_pool_id":    "us-east-1:...",
    "auth_role_arn":       "arn:aws:iam::...",
    "admin_group":         "admin",
    "user_group":          "user"
  },
  "storage": {
    "public_bucket":  "{id}-public",
    "private_bucket": "{id}-private"
  }
}
```

## Creating users

This stack uses invite-only auth — users must be created manually. Prefer `./scripts/create-user.sh`, which also adds the account to the `user` group.

```bash
# Create user
aws cognito-idp admin-create-user \
  --user-pool-id <user_pool_id> \
  --username user@example.com \
  --temporary-password 'TempPass1!' \
  --message-action SUPPRESS \
  --region us-east-1

# Set permanent password
aws cognito-idp admin-set-user-password \
  --user-pool-id <user_pool_id> \
  --username user@example.com \
  --password 'PermPass1!' \
  --permanent \
  --region us-east-1

# Default role
aws cognito-idp admin-add-user-to-group \
  --user-pool-id <user_pool_id> \
  --username user@example.com \
  --group-name user \
  --region us-east-1
```

Promote or demote with `./scripts/assign-role.sh`. Confirm with `aws cognito-idp admin-list-groups-for-user`.

## Structure

```
aws-cdk-cognito-s3-base/
├── base/
│   ├── bin/
│   │   ├── app.ts              ← CDK entry — stack name = CognitoS3BaseStack-{id}
│   │   ├── config.ts           ← your values (gitignored)
│   │   └── config.example.ts   ← template — commit this, not config.ts
│   ├── lib/base-stack.ts       ← CDK stack definition
│   └── scripts/
│       ├── deploy.sh           ← deploy + write base_outputs.json
│       └── check-stack.sh      ← older base-stack check; use validate-site.sh
├── scripts/
│   ├── build-site.sh           ← ask for an id, then ask before each deploy
│   ├── build-site.test.sh      ← prompt checks, no AWS
│   ├── validate-site.sh        ← report stacks and resources for this id
│   ├── destroy-site.sh         ← delete those stacks and retained resources
│   ├── site-aws.test.sh        ← fake-AWS checks for validate and destroy
│   ├── setup-amplify.sh        ← create the Amplify app and set branch variables
│   ├── setup-amplify.test.sh   ← prompt checks, no AWS
│   ├── create-user.sh          ← create one Cognito sign-in user
│   ├── create-user.test.sh     ← prompt checks, no AWS
│   ├── assign-role.sh          ← set admin or user, or backfill ungrouped users
│   ├── assign-role.test.sh     ← prompt checks, no AWS
│   ├── reset-email.test.sh     ← reset email keeps {####} and has no trailing period
│   ├── readme-product.test.sh  ← product page: linked repos, hostnames under Showcase
│   ├── git-hooks/pre-push      ← runs the shell checks before git push
│   ├── install-git-hooks.sh    ← links that hook into this clone
│   ├── setup-workflows.sh      ← write missing pull-request test workflows
│   └── setup-workflows.test.sh ← writes those files in a temporary folder
└── shared/
    └── types/base-outputs.ts   ← TypeScript type for base_outputs.json
```

## Estimated AWS costs

| Service | Free tier | Est. cost at low usage |
|---------|-----------|------------------------|
| Cognito | 50,000 MAUs free | $0 |
| S3 | 5GB free | ~$0.023/GB/month |
| Lambda | 1M calls/month free | $0 |
| API Gateway | 1M calls/month free | $0 |
| DynamoDB | 25GB + 200M req free | $0 |
| Textract | No free tier | $0.0015/page |

## Cleanup

```bash
# Destroy the stack (S3 buckets are retained by default — delete manually if needed)
cd base
npx cdk destroy CognitoS3BaseStack-{id}

# Delete retained S3 buckets
aws s3 rb s3://{id}-public --force
aws s3 rb s3://{id}-private --force
```

## Showcase

![Clone, deploy, add Dropbox, host the site, and upload files](docs/base-dropbox.gif)

[dliv-web](https://github.com/ltm893/dliv-web) is a live site built on this stack. It is a fork of the website template. Amplify serves `dev` at https://dev.dliv.com and `main` at https://dliv.com. `scripts/build-site.sh` does not clone it, and `scripts/setup-amplify.sh` will not connect it.
