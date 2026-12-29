# High Aspirations (`ha_web`)

The web app and API for High Aspirations, a mentoring program in Kansas City. It is one Rails application that serves two clients:

- **Web app** (server-rendered HTML): used by staff to run the program, and by mentors, mentees and guardians to follow along.
- **GraphQL API** (`POST /graphql`): used by the Flutter mobile app, [`ha_mobile`](https://github.com/highaspirationskc/ha_mobile).

**Shipping in one line:** merge to `dev` to deploy QA. Merge `dev` to `main` and push a `v*` tag to deploy production. See [Deployment](#deployment).

## Contents

- [What the app does](#what-the-app-does)
- [Tech stack](#tech-stack)
- [Getting started](#getting-started)
- [Everyday commands](#everyday-commands)
- [How the code is organized](#how-the-code-is-organized)
- [Development workflow](#development-workflow)
- [Deployment](#deployment)
- [Operations](#operations)
- [Secrets and outside services](#secrets-and-outside-services)
- [Rules and gotchas](#rules-and-gotchas)

## What the app does

| Area | What it covers |
| --- | --- |
| People | Users with one of six roles: admin, staff, mentor, mentee, guardian, volunteer. Mentees belong to a team and a mentor, and are linked to guardians through family members. |
| Events | A calendar of events, registration, and attendance. A kiosk page (`/events/:id/kiosk`) handles check-in at the door. |
| Points and rewards | Mentees earn points for attending events and spend them on incentives. Staff approve or deny each redemption and can adjust points by hand. |
| Olympic seasons | The program year is split into named seasons. Points and community service hours are totaled per season. |
| SEAS evaluations | A yearly self-evaluation. The mentee gets a link by email and in-app message on their enrollment anniversary, and staff or their mentor review the answers. |
| Community service | Logged hours that staff can review. |
| Grade cards | Uploaded report cards, visible to the mentee, their guardians, their mentor and staff. |
| Messages | In-app threads with live updates on the web and push notifications on mobile. Includes a shared support inbox for staff. |
| Saturday Scoops | News posts with an image or video, optionally scheduled for a publish date. |

## Tech stack

| Layer | Choice |
| --- | --- |
| Language and framework | Ruby 4.0.10 (`.ruby-version`), Rails 8.1 |
| Database | SQLite everywhere, including production |
| Jobs, cache, websockets | Solid Queue, Solid Cache and Solid Cable, each with its own SQLite file in production |
| Front end | Hotwire (Turbo and Stimulus), Tailwind CSS, import maps, Propshaft. No Node or JavaScript build step. |
| API | `graphql-ruby`, with GraphiQL at `/graphiql` |
| Auth | `has_secure_password`. Sessions for the web, bearer tokens for the API. |
| Media | Cloudflare Images and Cloudflare Stream |
| Email and push | SendGrid (SMTP) and Firebase Cloud Messaging |
| Tests and checks | Minitest, Capybara with headless Chrome, RuboCop (Rails Omakase), Brakeman |
| Hosting | Docker containers on two VPSs, deployed with Kamal from GitHub Actions |

There is no Redis, Postgres or separate worker process to run.

## Getting started

You need:

- Ruby 4.0.10, through any version manager
- A C compiler and the libyaml headers, for building gems
- Google Chrome, only for the system tests

You do **not** need the master key or any other secret to run the app or its tests.

```sh
git clone https://github.com/highaspirationskc/ha_web.git
cd ha_web
git switch dev
bin/setup
```

`bin/setup` installs gems, creates the database, loads sample data and starts the server at <http://localhost:3000>. The first run takes about a minute. After that, start the app with `bin/dev`, which runs the server and the Tailwind watcher together. To set up without starting the server, for example from a script or a coding agent, use `bin/setup --skip-server`.

### Sample accounts

Every seeded account uses the password `Password1!`. The login page prefills the admin account in development.

| Role | Email |
| --- | --- |
| Admin | `admin@example.com` |
| Staff | `staff@example.com` |
| Mentor | `blue.mentor1@example.com` |
| Mentee | `blue.mentee1@example.com` |
| Guardian | `blue.parent@example.com` |

Admins can also view the app as another user from that user's page, which is the quickest way to check what each role sees.

### What is different without the master key

- **Images and video:** uploads fail with "Cloudflare is not configured properly", and seeded pictures appear broken.
- **Push notifications:** skipped, with an error in the log.
- **Email:** not delivered in development. Read it in the server log, or see the templates at <http://localhost:3000/rails/mailers>.

### Calling the API

Log in to get a token:

```sh
curl http://localhost:3000/graphql \
  -H 'Content-Type: application/json' \
  -d '{"query":"mutation { login(input: { email: \"admin@example.com\", password: \"Password1!\" }) { token errors } }"}'
```

Then send it with each request as `Authorization: Bearer <token>`. Tokens are stored hashed and are removed after about 30 days without use.

## Everyday commands

| Task | Command |
| --- | --- |
| Start the app | `bin/dev` |
| Run unit and integration tests | `bin/rails test` |
| Run one file, or one test | `bin/rails test test/models/user_test.rb` (add `:42` for a line) |
| Run browser tests | `bin/rails test:system` |
| Check style, or fix it | `bin/rubocop`, `bin/rubocop -a` |
| Security scans | `bin/brakeman`, `bin/importmap audit` |
| Run every check | `bin/ci` |
| Open a console | `bin/rails console` |
| Wipe and reseed the local database | `bin/setup --reset --skip-server` |

## How the code is organized

```text
app/
  controllers/   Web pages. Signed-in pages inherit from AuthenticatedController.
  graphql/       The mobile API: types/, mutations/, and the schema.
  services/      Business logic shared by the web app and the API.
  messages/      In-app messages the system sends, one class per message.
  jobs/          Background jobs. Schedules are in config/recurring.yml.
  javascript/    Stimulus controllers.
  models/, views/, mailers/, helpers/
config/
  deploy.yml       Kamal: production, and the base for QA
  deploy.dev.yml   Kamal: QA overrides
db/seeds.rb        Sample data
test/              Mirrors app/. Helpers such as create_mentor_user are in test_helper.rb.
```

### Ideas to know before changing things

- **Roles are separate records.** A `User` has one profile: `Staff`, `Mentor`, `Mentee`, `Guardian` or `Volunteer`. An admin is a `Staff` record with `permission_level: "admin"`.
- **Permissions live in one file,** `app/services/authorization.rb`. It holds the table of what each role can do, plus the rules for who can message whom. Check permissions with `user.can?(:edit, :events)`.
- **The web app and the API are separate entry points.** They share models and services, but each does its own permission checks. A rule added to a controller does not protect the matching GraphQL mutation. The API is also stricter in places: managing teams, events, event types, seasons and event logs there needs an admin, while standard staff can do it in the web app.
- **Points are a ledger.** A balance is the sum of `PointLog` rows, never a stored number. Checking in to an event or redeeming an incentive creates the row. Denied and refunded redemptions are left out of the sum.
- **Seasons have no year.** An `OlympicSeason` stores only start and end days, and Winter crosses New Year. Use `OlympicSeasonService` for the dates. Balances cover the current season only.
- **SEAS evaluations keep a copy of their questions.** Editing the questionnaire does not change evaluations already sent.

## Development workflow

`dev` is the working branch and `main` is what gets released. GitHub shows `main` as the default branch, so check the base branch when you open a pull request.

1. Branch from an up-to-date `dev`.
2. Make the change, with tests, and run `bin/ci`.
3. Open a pull request **into `dev`**. CI runs the tests, browser tests, RuboCop, Brakeman and the import map audit.
4. Merge when CI is green. The merge deploys QA.
5. Check the change on QA before releasing it.

GitHub does not enforce any of this: there are no branch protection rules, so a red pull request can still be merged.

Dependabot opens grouped update pull requests against `dev` each week. Major versions are skipped and need to be upgraded by hand.

## Deployment

| | QA | Production |
| --- | --- | --- |
| Trigger | Push or merge to `dev` | Push a `v*` tag |
| URL | <http://srv1868594.hstgr.cloud> (no HTTPS) | <https://api.highaspirationskc.org> |
| Workflow | `.github/workflows/deploy-dev.yml` | `.github/workflows/deploy.yml` |
| Kamal config | `deploy.yml` plus `deploy.dev.yml` | `deploy.yml` |

Pushing to `main` runs CI but does **not** deploy.

Both workflows can also be started by hand from the GitHub Actions page. Starting `deploy.yml` that way deploys the chosen branch or tag straight to production, so treat it like pushing a tag.

Both workflows run `bin/rails test`, then Kamal builds the Docker image, pushes it to Docker Hub and swaps the container once `/up` responds. Pending migrations run as the new container starts. A deploy takes about four minutes.

### Release to production

1. Confirm the change works on QA.
2. Open a pull request from `dev` into `main`, and merge it with a merge commit once CI is green.
3. Wait for CI to pass on `main`. The deploy workflow does not wait for it, and it skips the browser tests, RuboCop and the security scans.
4. Tag the merge commit with the next version:

   ```sh
   git switch main && git pull
   git tag --sort=-v:refname | head -1   # latest version
   git tag vX.Y.Z
   git push origin vX.Y.Z
   ```

   Creating a GitHub release with a new tag on `main` does the same thing: `gh release create vX.Y.Z --target main --generate-notes`.

5. Watch the run, then check the site:

   ```sh
   gh run list --workflow=deploy.yml --limit 1
   curl -i https://api.highaspirationskc.org/up
   ```

A `v*` tag deploys whatever commit it points to, on any branch, so make sure you are on `main`.

### When a deploy fails

Read the log with `gh run view <run-id> --log-failed`. If it failed before the new container started, such as an SSH timeout, the old version is still running. A healthy `/up` therefore does not prove the new version is live, so check the workflow result as well.

For a temporary failure, retry with `gh run rerun <run-id> --failed`. There is no need for a new tag.

To undo a bad release, use `bin/kamal rollback <full-git-sha>` with the commit of an earlier release. This does not reverse migrations.

## Operations

Kamal commands run from your machine and need SSH access to the server, plus a `.kamal/secrets` file (ignored by git) containing `KAMAL_REGISTRY_PASSWORD` and `RAILS_MASTER_KEY`. For QA, name the file `.kamal/secrets.dev` and add `-d dev` to the command.

| Task | Production command |
| --- | --- |
| Follow the logs | `bin/kamal app logs -f` |
| See the running version (a git SHA) | `bin/kamal app version` |
| Open a Rails console on live data | `bin/kamal console` |
| Open a shell in the container | `bin/kamal shell` |

**Without `-d dev`, every Kamal command acts on production.** Deploy through GitHub Actions rather than with a local `kamal deploy`.

**Data:** all databases are SQLite files in a Docker volume on the server: `ha_web_storage` in production and `ha_web_dev_storage` on QA. Backups are handled by the hosting provider, not by this repository, so keep them turned on if you change the hosting plan or move servers.

**Background jobs** run inside the web process. Scheduled in production and QA, in Central Time:

| Job | When | Purpose |
| --- | --- | --- |
| `SeasAnniversaryJob` | Daily, 8am | Sends SEAS evaluations to mentees on their enrollment anniversary |
| `TokenCleanupJob` | Daily, 3am | Removes unused API tokens |
| Solid Queue cleanup | Hourly | Clears finished jobs |

## Secrets and outside services

App credentials are encrypted in `config/credentials.yml.enc` and unlocked by `config/master.key`, which is never committed. Ask the project owner for the key, then edit with `bin/rails credentials:edit`.

| Credential | Used for |
| --- | --- |
| `sendgrid.api_key` | Email |
| `cloudflare.images`, `cloudflare.stream` | Image and video uploads |
| `firebase` | Push notifications |

GitHub Actions settings:

| Name | Used by |
| --- | --- |
| `RAILS_MASTER_KEY` | Production, and the test step of both deploy workflows |
| `HA_DEPLOY_KEY` (SSH) | Production |
| `DEV_RAILS_MASTER_KEY`, `HA_DEV_DEPLOY_KEY` (SSH) | QA |
| `KAMAL_REGISTRY_PASSWORD` (Docker Hub) | Both |
| `DEV_DEPLOY_ENABLED` (a variable) | QA deploys only while this is `true` |

**QA uses the real services.** There is one credentials file, so QA shares the SendGrid, Cloudflare and Firebase accounts with production. It can send real email, and links in that email point to the production site. Use test addresses there. It also means `DEV_RAILS_MASTER_KEY` has to hold the same key as `RAILS_MASTER_KEY`, despite the comments in the QA config, so change both together.

## Rules and gotchas

For anyone changing this code, including coding agents:

- **Never release to production without explicit approval.** That means no `v*` tags, no manual runs of `deploy.yml`, and no local `bin/kamal deploy`.
- Start branches from `dev` and target `dev`. Only release pull requests go to `main`.
- Never run `db:seed`, `db:seed:replant` or `db:reset` against production. Replant and reset delete everything, and the seeds create accounts with a public password.
- This repository is public. Do not commit secrets or real people's data.
- **Check permissions in every GraphQL field and mutation.** `AuthenticatedMutation` and `require_authentication!` only confirm that someone is signed in, not what they may do. For admin-only work, inherit from `AdminMutation` or call `require_admin!`. In types, wrap personal data in `admin_or_self?`. Add a test for each role that should be refused, as in `test/graphql/admin_access_test.rb`.
- Put logic that both clients need in `app/services`.
- The mobile app calls the production API, and people may be on older versions. Add to the GraphQL schema freely, but do not rename or remove fields without checking `ha_mobile`.
- A rollback leaves the new database schema in place, so write migrations that the previous version can run with.
- When upgrading Ruby, change `.ruby-version` and `RUBY_VERSION` in the `Dockerfile` together.
- Browser tests stop with an error on any Capybara version other than 3.40.0. That is deliberate: `test/application_system_test_case.rb` carries a temporary Chrome fix to delete when Capybara ships its own.
- Use `bin/dev`, not `bin/rails server`, when working on styles. Otherwise Tailwind does not rebuild.
- `TestModel` is leftover scaffolding with no routes. Ignore it.
- `CLAUDE.md` is ignored by git, so shared instructions for agents belong in this file.
