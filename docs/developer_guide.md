# Developer setup and workflow

This guide collects the usual setup, Git, and validation steps for contributors.
Use the linked documentation for full instructions and troubleshooting.

## Set up the project

1. Fork and clone the repository, then open a terminal in the project directory.
2. On Windows, use Ubuntu with WSL 2; see the [WSL setup guide](ubuntu_wsl_setup.md).
3. Follow [Dashboard Setup](setup.md) to install dependencies, configure the
   application and database, and start the development server.

## Start work on a change

Add the main repository as `upstream` if you have not already, then create a
branch from the latest `master`:

```bash
git remote add upstream https://github.com/WikiEducationFoundation/WikiEduDashboard.git
git fetch upstream
git checkout master
git pull upstream master
git checkout -b my-change
```

After making your changes, check what will be included and push your branch to
your fork:

```bash
git status
git add path/to/changed-file
git commit -m "Describe the change"
git push --set-upstream origin my-change
```

See the [Git workflow guide](git.md) for rebasing, cherry-picking, and other
Git tasks. Follow [Contributing](../CONTRIBUTING.md) for pull request guidance.

## Run tests and linters

Run the relevant checks before opening a pull request:

```bash
# Run one Ruby spec file
bundle exec rspec spec/path/to/spec.rb

# Run the full Ruby suite and archive its coverage output
bin/full-suite

# Run JavaScript tests
yarn test

# Check Ruby style
bundle exec rubocop

# Check JavaScript in test/ and root-level files
yarn lint-non-build

# Check application JavaScript
yarn lint
```

For browser-based feature specs, follow the browser prerequisites in
[Dashboard Setup](setup.md) and use `bin/feature-spec`. For more testing
options, see [Testing](testing.md). If you change stylesheets, run `yarn build`
before feature specs that depend on the updated styles.

## More developer documentation

- [Dashboard Setup](setup.md)
- [Testing](testing.md)
- [Git workflow](git.md)
- [Front end](frontend.md)
- [Troubleshooting](troubleshooting.md)
