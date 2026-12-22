# warm_cold

Finds pages your Rails app keeps serving from the cache after the data behind them changed.

A forgotten `touch: true` raises no error and fails no test, because tests run with caching off. warm_cold turns caching on and uses the requests your tests already send:

1. open the cached pages, so the cache is warm
2. send the write the test is about to send, and run the jobs it enqueues
3. open the pages again, from the warm cache and with `If-None-Match`, as a browser would
4. open them once more from an empty cache

Step 4 is right by definition. If step 3 differs, someone is looking at an old page. Then it does the same for two people who open the same page after each other.

```
1. fragment cards/_card, key cards/#
   after BoardsController#update: GET /boards/{boards.slug}/cards
     served  <small>on Launch</small>
     fresh   <small>on Relaunch</small>
     example ./spec/boards_spec.rb[1:6]

FAILED: 1 cached thing goes stale.
```

## Use

```ruby
gem "warm_cold", group: :test
```

```
bundle exec warm_cold                       # the whole suite
bundle exec warm_cold --since origin/main   # only what the files in this branch can affect
bundle exec warm_cold --budget 300          # stop comparing after five minutes, and say what was left out
```

The first run records which pages and writes your suite has, in `tmp/warm_cold`. Keep that directory between CI runs, and run with `--record` now and then. The gem does nothing in a normal test run.

The suite only drives the app in these runs. Every request is replayed, so an example that expects a call exactly once can fail in `tmp/warm_cold/*.log`. That does not break your build, but what a failing example skips is not compared, so the command prints how many failed.

It exits with 1 when something goes stale, and also when it compared nothing. An app without fragment caches, `Rails.cache` or `fresh_when` has nothing to gain from it.

RSpec and Minitest, fixtures and factories. Integration tests, request specs, and Capybara with `rack_test`.

### Someone else

Without configuration the next visitor is signed out. To compare two people who are signed in, say how to sign in, in `config/warm_cold.rb`:

```ruby
WarmCold.next_viewer do |session|
  user = FactoryBot.create(:user)
  session.post "/login", params: { email: user.email, password: user.password }
end
```

The block may also return request headers.

## What it does not see

- Pages no test opens, and writes no test sends. The report lists cached pages it never compared.
- Pages that are wrong even when rendered from scratch.
- Changes to templates or helpers. It compares data changes only.
- Caches outside `Rails.cache` and Action Controller: a CDN, page caching to files, `max-age`, Redis used directly, memoized constants.
- Examples that replace `Rails.cache` with a stub.
- Controller specs, system tests in a real browser, and Sidekiq workers that are not Active Jobs.

An entry that expires within an hour is reported apart, and does not fail the run.

## Development

```
bundle install
bundle exec rake test
```
