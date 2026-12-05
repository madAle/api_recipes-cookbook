# Labs

A lab tries a recipe against the real service. It starts the service in Docker
on the machine that runs it, makes every call of the recipe with its
parameters, checks what the service did, and removes everything it started.

| Lab | Service | Calls of the recipe |
| --- | --- | --- |
| [`rabbitmq`](rabbitmq) | RabbitMQ 4.4.1, a cluster of three nodes | 199 |

A lab is optional: a recipe without one is checked as every recipe is, by
`api_recipes check` and by the examples of its `Usage` comment.

## What you need

- Docker with Compose, and Docker running: `docker compose ls` must answer.
- Ruby and Bundler. The CI uses Ruby 3.4.

From the root of the repository:

    $ bundle install

`Gemfile.lock` is not versioned, so a lab runs with the newest published
api_recipes. The `Gemfile` names `json` so that the labs run with json 3, the
one that refuses a key written twice in an object.

## Running a lab

    $ bundle exec rspec labs/rabbitmq/spec

The run starts the services, waits until they are ready, and writes one line
that says which gem is loaded and from where, which json, which image, and
where the service listens:

    lab rabbitmq: api_recipes 3.0.0.beta5 from /path/to/api_recipes.rb, json 3.1.0, the image of compose.yml, service at 127.0.0.1:54321, RabbitMQ 4.4.1

The port is a free one of your machine, on 127.0.0.1 only, and changes at every
run. At the end the run stops the services and removes their containers,
networks and volumes, also when an example failed or you pressed Ctrl-C once.

One file at a time works too, and is the way to work on one area:

    $ bundle exec rspec labs/rabbitmq/spec/vhosts_spec.rb

A lab has one Compose project with a fixed name, `api-recipes-lab-NAME`: start
one run of a lab at a time on a machine. The suite talks only to the service it
started. It deletes users and virtual hosts, so there is no way to point it at
another broker.

### What a run checks at its end

- **Every call of the recipe was made.** Only on a complete run: every spec
  file of the lab, no filter, no interrupt. A call without an example makes the
  run fail and is named. A partial run says how many calls it made and skips
  this check.
- **No secret of the lab is in the log of the gem.** The lab declares every
  password it uses, and the ones of the users that the suite makes. A run fails
  if the log of the gem holds one of them, and also when a call left no request
  line in that log, because then the check did not see it.
- **The services are stopped**, whatever the two checks found.

When a call does not answer what the example expects, the message shows the
verb, the path without the query string, the code and the start of the body,
with the declared secrets replaced by `[FILTERED]`. It never shows a header.

### Options

| Variable | What it does |
| --- | --- |
| `API_RECIPES_PATH=/path/to/api_recipes` | takes the gem from a checkout, in place of the published one. Run `bundle install` again after you set it or take it away |
| `LAB_KEEP=1` | leaves the services up at the end, and writes their address and the command that stops them. It is for looking at the service after a run: the next run starts from nothing all the same |
| `LAB_IMAGE_TAG=4-management` | another tag of the image of the service, for one run. With it the suite does not compare the exact version of the service |

### Stopping a lab by hand

After two Ctrl-C, or when the run was killed, the services stay up. The next
run of the same lab removes them before it starts. To remove them now:

    $ docker compose -p api-recipes-lab-rabbitmq -f labs/rabbitmq/compose.yml --profile '*' down --volumes --remove-orphans

This is the only command a lab uses to remove anything, and it names the
project of the lab: nothing else of your Docker is touched.

## Writing a lab

A lab is for a service that runs in Docker. Its files:

    labs/NAME/compose.yml             the services
    labs/NAME/spec/spec_helper.rb     declares the lab
    labs/NAME/spec/AREA_spec.rb       one file for each area of the API

`NAME` is the name of the recipe: the lab loads `recipes/NAME.recipe.yml` of
your working copy, so a pull request that changes a recipe tries the changed
recipe.

### `compose.yml`

- Name the project `api-recipes-lab-NAME`, with `name:` at the top of the file.
  The kit runs every command with that project, and removes what belongs to
  it. Do not give a name to a container or to a network: they take the one of
  the project.
- Publish only the port the suite needs, on 127.0.0.1, and let Docker choose
  the port of your machine: `"127.0.0.1::15672"`.
- Give every service a health check. The kit starts the services with
  `up --wait`.
- Write the exact tag of the image, the version the recipe is checked against,
  as the default of a variable: `image: rabbitmq:${LAB_IMAGE_TAG:-4.4.1-management}`.
- Everything the lab starts is a service of this file. A service that the suite
  starts later, such as a client, gets a profile, and the suite starts it by
  name with `lab.compose.start('NAME', profile: 'PROFILE')`.
- Users and passwords are written in the files. Give them names that say what
  they are, such as `recipe-lab-password`. They are never the credentials of a
  real service, and never come from the environment.

### `spec_helper.rb`

```ruby
require_relative '../../support/lab'

Lab.define(
  recipe: 'rabbitmq',
  service: 'rmq1', port: 15_672,
  values: lambda { |port|
    { basic_auth: { user: 'recipe-lab', pass: 'recipe-lab-password' },
      variables: { protocol: 'http', host: '127.0.0.1', port: port } }
  },
  secrets: ['recipe-lab-password'],
  ready: ->(api) { api.nodes.run.data.count { |node| node['running'] } == 3 },
  banner: ->(api) { "RabbitMQ #{api.overview.run.data['rabbitmq_version']}" }
)
```

| Option | What it is |
| --- | --- |
| `recipe` | the name of the recipe, and of the folder of the lab |
| `service`, `port` | the Compose service that answers the requests, and its port inside the container |
| `values` | given the port on your machine, what `config.values` holds for the recipe |
| `secrets` | every password the lab uses, each at least 8 characters long |
| `ready` | optional: given the api, true when the service can be used. `up --wait` says only that the health checks pass |
| `banner` | optional: given the api, a text for the first line of the run |

One rspec process runs one lab: a second `Lab.define` raises.

### The spec files

Every example can use:

| Helper | What it does |
| --- | --- |
| `api` | the api of the recipe, configured for the service of the lab |
| `call(endpoint, expect: 200..299)` | makes one call and notes it as made. Returns the response, also when the gem raised for its code. The example fails when the code is not one of `expect` (a code, a range, or a list), and when the gem refused a 2xx |
| `data(response)` | the parsed body, `nil` for an empty one |
| `eventually(seconds = 40) { }` | calls the block until it gives a value; `nil` when the time is over. Requests made with `run` inside it are not noted |
| `secret(value)` | declares a password that the suite makes, and returns it |
| `usage_lines` | the lines of Ruby of the `Usage` comment of the recipe |
| `lab` | the run: `lab.fixed_image?`, `lab.compose.start`, `lab.compose.stop` |

The rules that keep a suite readable when it fails:

- One file for each area. A file makes what it needs in `before(:context)`,
  with names of its own, and deletes it in `after(:context)`. No file counts on
  what another one left, and each file passes when it runs alone.
- Inside a file the examples run in the order they are written, because a call
  builds on the one before. When an example in the middle fails, the ones after
  it may fail too: read the first.
- Every call of the recipe goes through `call`, in one file. A request that
  only prepares or checks something uses `run`.
- A spec file never calls `ApiRecipes.configure` and never touches the logger
  of the gem: the kit configures the gem and reads its log.
- No fixed wait. What the service does a moment later is waited for with
  `eventually`.
- A check on a list of the whole service looks for the items of the file, not
  for a total.
- A file that changes something of the whole service puts it back.
- A known defect of the service is written as the expected answer, with a
  comment. When a new version fixes it the weekly run turns red, and that is
  the moment to update the recipe.
- Do not `expect` on a whole body, and do not print one. RSpec would show it as
  it is, and a body can hold the hash of a password. The replacement of the
  secrets covers only the messages that the kit writes.

Then add the lab to the table at the top of this file and to the `Lab` column
of the [table of recipes](../README.md#recipes), and give it a job in
[`.github/workflows/labs.yml`](../.github/workflows/labs.yml), with its paths.

### The kit

[`support`](support) is what every lab shares: the commands of Compose, the
configuration of the gem, the note of the calls, the search for secrets in the
log. It uses the Ruby standard library and RSpec. Its own specs start no
container:

    $ bundle exec rspec labs/support/spec

## Recipes for an API that does not run in Docker

No lab for such an API exists yet, and the kit starts only services in Docker.
If you want to try a recipe against an API of this kind, this is what a lab
will ask of you, and how it will take the values.

Prepare, and write down in the pull request:

- how a token is obtained, and the smallest set of permissions the suite needs;
- a test account, never one with real data: the suite makes and deletes things;
- what the suite makes and deletes, so that someone else can run it knowing
  what happens to the account;
- the rate limits that matter for a complete run.

The values will be given in one of two ways. As environment variables at the
start:

    $ LAB_GITHUB_TOKEN=... bundle exec rspec labs/github/spec

or in a file `labs/NAME/.env`, which git ignores already, beside a versioned
`labs/NAME/.env.example` that has the names and no value. A value of the
environment wins over the one of the file.

Every value given this way is declared among the secrets of the lab, so that
the kit looks for it in the log and takes it out of its messages. With a real
token the last rule of the spec files matters most: an `expect` on a body shows
the body as it is.

A lab of this kind is run by hand, on the machine of whoever has the token. The
CI of this repository runs none: it has no secret, and a pull request from a
fork would get none.

The part of the kit that runs without Docker and the reader of `.env` do not
exist yet. They come with the first lab of this kind.
