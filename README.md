# PR radar

A Mac menu bar app for your GitHub reviews. It replaces the GitHub Slack app notifications, and it skips bots.

<img width="1109" height="728" alt="CleanShot 2026-12-18 at 10 38 38 AM" src="https://github.com/user-attachments/assets/4a1cce56-c9f7-42ce-9928-5fdf71f57565" />
<img width="618" height="303" alt="CleanShot 2026-12-18 at 10 38 06 AM" src="https://github.com/user-attachments/assets/655d0be8-7b23-41c0-871b-0c12830a0ef1" />

## What it does

PR radar checks GitHub every 2 minutes and notifies you when:

- someone requests your review, or requests it again
- a PR you reviewed without approving gets new commits
- a person comments on or reviews your PR
- a person mentions you, or replies in a review thread you commented in
- a person approves your PR

Comments from bots, for example CodeRabbit and GitHub Actions, do not notify you. The menu bar shows how many items wait for you.

## Requirements

- A Mac with Apple silicon and macOS 13 or later
- The Xcode Command Line Tools. To install them, run:

  ```bash
  xcode-select --install
  ```

- The GitHub CLI, signed in to your GitHub account:

  ```bash
  brew install gh
  gh auth login
  ```

- Read access to this repository

## Install

Run:

```bash
gh repo clone MPeloquin/pr-radar ~/pr-radar && ~/pr-radar/build.sh install
```

The script builds the app on your Mac, copies it to `~/Applications/PR radar.app` and opens it.

When the app opens for the first time:

1. Click **Allow** when macOS asks to show notifications.
2. Find the PR radar icon in the menu bar. If you do not see it, turn it on in **System Settings > Menu Bar**.
3. To start the app with your Mac, click the icon, then click **Open at login**.

## Use

- Click the menu bar icon to see your review requests and new activity. Click an item to open it on GitHub.
- Click **Open PR radar** to see all your PRs in the window.
- In the window, the clock button hides a PR until the next push. The ✕ button hides it until your review is no longer requested.
- Close or minimize the window to keep only the menu bar icon.

## Update

```bash
cd ~/pr-radar && git pull && ./build.sh install
```

## Uninstall

1. Click the menu bar icon, then click **Quit PR radar**.
2. Run:

   ```bash
   rm -rf ~/Applications/"PR radar.app" ~/pr-radar
   defaults delete local.prradar
   ```
