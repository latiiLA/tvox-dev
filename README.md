# tvox_dev

Development bench for Frappe and ERPNext with the `tvox_dev` custom app. This repository is the Frappe app. Frappe and ERPNext are cloned by bench; they are not stored in this repo.

## Version

Frappe and ERPNext are pinned to **`version-16`**, which is the line the existing bench already runs. The versions below are the Frappe v16 column of the [installation guide](https://docs.frappe.io/framework/user/en/installation). Frappe `version-16` itself declares `requires-python = ">=3.14,<3.15"`.

| Dependency | Required for version-16 |
| --- | --- |
| Python | 3.14 |
| Node.js | 24 |
| MariaDB | 11.8 |
| Redis | 6 or newer |
| Yarn | 1.22 or newer (classic 1.x) |
| pip | 25.3 or newer, inside the bench virtualenv |
| uv | used to install Python 3.14 and to create the bench virtualenv |
| cron | bench backup schedule |

PDFs use Chromium. Bench downloads it on its own; `bench setup-chrome` downloads it ahead of time.

| App | Remote | Branch |
| --- | --- | --- |
| Frappe | https://github.com/frappe/frappe.git | `version-16` |
| ERPNext | https://github.com/frappe/erpnext.git | `version-16` |
| tvox_dev | https://github.com/latiiLA/tvox_dev.git | `main` |

Those pins live in [`apps.json`](apps.json). `pyproject.toml` requires Python 3.14 and sets `tool.bench.frappe-dependencies` to Frappe `>=16.0.0,<17.0.0` and ERPNext `>=16.0.0,<17.0.0`, so a bench on any version-16 release (including 16.33) can install tvox_dev. `tvox_dev/hooks.py` sets `required_apps = ["erpnext"]`.

## Layout

The git root is the Frappe app, which is what `bench get-app` expects:

```text
tvox_dev/
  pyproject.toml          # project.name = "tvox_dev"
  apps.json               # frappe, erpnext, and tvox_dev branch pins
  scripts/setup_bench.sh
  tvox_dev/
    hooks.py              # required_apps = ["erpnext"]
    modules.txt
    patches.txt
    tvox_dev/                 # module package
```

`bench get-app https://github.com/latiiLA/tvox_dev.git` clones the repo into `apps/tvox_dev`. That directory name matches `project.name`, so bench installs the app as `tvox_dev`. If the git folder name ever differs, bench renames it to the name in `pyproject.toml`.

## Add tvox_dev to an existing version-16 bench

From the bench directory, with `<branch>` set to the branch you want (`main` after this is merged, or the working branch until then):

```bash
cd ~/frappe-bench
bench get-app https://github.com/latiiLA/tvox_dev.git --branch <branch>
bench --site <site> install-app erpnext
bench --site <site> install-app tvox_dev
```

ERPNext has to be on the site before tvox_dev. `required_apps` is enforced by `install-app`. If that site already has ERPNext, the `install-app erpnext` command reports that and you continue with tvox_dev.

With the repository named `tvox_dev`, `bench get-app --resolve-deps` reads `tvox_dev/hooks.py` and finds `required_apps`. `install-app` still refuses to install `tvox_dev` until ERPNext is on the site, which is why the commands above install ERPNext first.

## WSL Ubuntu setup

Use Ubuntu 24.04 or newer on WSL2. From that Ubuntu shell, install the packages that do not have a version-16 pin, plus build libraries WeasyPrint needs:

```bash
sudo apt update
sudo apt install -y \
  git curl ca-certificates wget build-essential pkg-config \
  python3-pip python3-venv \
  libffi-dev libssl-dev \
  redis-server redis-tools cron \
  libcairo2 libcairo2-dev libpango-1.0-0 libpango1.0-dev \
  libgdk-pixbuf-2.0-0 shared-mime-info
```

Ubuntu 24.04's own MariaDB is 10.11. Version-16 needs 11.8, from MariaDB's repository:

```bash
curl -fsSL https://r.mariadb.com/downloads/mariadb_repo_setup | sudo bash -s -- --mariadb-server-version="mariadb-11.8"
sudo apt update
sudo apt install -y mariadb-server mariadb-client libmariadb-dev
mariadbd --version   # 11.8.x
```

Node.js 24 and classic Yarn, then uv and Python 3.14. The install guide uses these commands:

```bash
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
# close and reopen the terminal, or: source ~/.bashrc
nvm install 24
npm install -g yarn@1
node -v    # v24.x
yarn -v    # 1.22 or newer

curl -LsSf https://astral.sh/uv/install.sh | sh
# close and reopen the terminal, or: source ~/.bashrc
export PATH="$HOME/.local/bin:$PATH"
uv python install 3.14
uv tool install frappe-bench
uv --version
bench --version
```

Clone this repo and create the bench:

```bash
git clone https://github.com/latiiLA/tvox_dev.git
cd tvox_dev
cp .env.example .env
```

Edit `.env` and set `ADMIN_PASSWORD` and `DB_ROOT_PASSWORD`. Quote values that contain spaces or shell characters. `.env` is gitignored. The script also prompts when those variables are missing and stdin is a terminal.

```bash
chmod +x scripts/setup_bench.sh
./scripts/setup_bench.sh
```

The script reads the branches from `apps.json`, then:

1. Installs uv if needed, then Python 3.14, Node.js 24, and Yarn 1.22+.
2. Installs MariaDB 11.8 when the server is older, writes the `utf8mb4` config, and sets the MariaDB root password from the environment.
3. Runs `bench init --frappe-branch version-16` into `~/frappe-bench` (override with `BENCH_PATH`).
4. Checks that the bench virtualenv's pip is 25.3 or newer.
5. Runs `bench get-app` for ERPNext `version-16` and for this repo.
6. Creates the site from `SITE_NAME` (the prompt suggests `tvox_dev.localhost` only when you are at a terminal).
7. Installs ERPNext, then tvox_dev, and turns on `developer_mode`.

Re-running the script skips a bench, app, site, or `install-app` that is already in place. It refuses to reuse a bench whose Frappe checkout is not `version-16`. Point `BENCH_PATH` at a new directory in that case.

Start the bench:

```bash
cd ~/frappe-bench
bench start
```

Open http://127.0.0.1:8000 and log in as **Administrator** with the password from `.env`. From a browser on Windows, open http://localhost:8000.

### Same steps without the script

```bash
export PATH="$HOME/.local/bin:$PATH"
uv python install 3.14
bench init \
  --python "$(uv python find 3.14)" \
  --frappe-branch version-16 \
  --frappe-path https://github.com/frappe/frappe.git \
  ~/frappe-bench
cd ~/frappe-bench
bench set-config -g developer_mode 1
bench get-app https://github.com/frappe/erpnext.git --branch version-16
bench get-app https://github.com/latiiLA/tvox_dev.git --branch main
bench new-site tvox_dev.localhost \
  --db-root-password "$DB_ROOT_PASSWORD" \
  --admin-password "$ADMIN_PASSWORD"
bench --site tvox_dev.localhost install-app erpnext
bench --site tvox_dev.localhost install-app tvox_dev
bench --site tvox_dev.localhost set-config developer_mode 1
bench use tvox_dev.localhost
bench build
bench setup-chrome
bench start
```

`apps.json` also works with `bench init --apps_path` and with [frappe_docker](https://github.com/frappe/frappe_docker). Frappe itself is selected with `--frappe-branch` / `FRAPPE_BRANCH`, not by installing it a second time from the app list. For a Docker image build, pass an `apps.json` that contains only the ERPNext and tvox_dev objects, and set:

```bash
FRAPPE_PATH=https://github.com/frappe/frappe
FRAPPE_BRANCH=version-16
```

```bash
jq 'map(select(.url | contains("github.com/frappe/frappe.git") | not))' apps.json > /tmp/apps.docker.json
```

## Where customizations go

Change this repo, not the `frappe` or `erpnext` checkouts inside the bench. After `get-app`, the bench copy is `~/frappe-bench/apps/tvox_dev`. Commit there (or in a clone of `latiiLA/tvox_dev`) and push. DocTypes you create in developer mode are exported into that app.

To point the script at a branch other than `main`:

```bash
TVOX_DEV_BRANCH=my-branch ./scripts/setup_bench.sh
```

## Troubleshooting

### MariaDB charset, version, or root login

`bench new-site` fails if the server is older than MariaDB 11.8 or the charset is not `utf8mb4`. Check the server with `mariadbd --version`. On Ubuntu 24.04, `apt install mariadb-server` installs 10.11. The setup script runs MariaDB's `mariadb_repo_setup` with `--mariadb-server-version=mariadb-11.8` when that happens. You can run the same two commands from the WSL section above.

Ubuntu also makes `root@localhost` a unix-socket account, which shows up as `ERROR 1698 (28000): Access denied for user 'root'@'localhost'` when bench connects with a password.

The script writes `/etc/mysql/mariadb.conf.d/99-frappe.cnf`:

```cnf
[mysqld]
character-set-client-handshake = FALSE
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci

[mysql]
default-character-set = utf8mb4
```

Restart MariaDB after editing it. On WSL with systemd (`systemd=true` in `/etc/wsl.conf`):

```bash
sudo systemctl restart mariadb
sudo mysql -Nse "SHOW VARIABLES LIKE 'character_set_server'"
sudo mysql -Nse "SHOW VARIABLES LIKE 'collation_server'"
```

Keep socket login for `sudo mysql` and add a password bench can use:

```sql
ALTER USER 'root'@'localhost' IDENTIFIED VIA unix_socket OR mysql_native_password USING PASSWORD('the-password-from-your-env');
FLUSH PRIVILEGES;
```

Do not put that password in the repo. If MariaDB will not start on WSL without systemd, create the socket directory and start it in the foreground's safe wrapper:

```bash
sudo mkdir -p /run/mysqld
sudo chown mysql:mysql /run/mysqld
sudo mysqld_safe --datadir=/var/lib/mysql --user=mysql &
```

To turn systemd on, add this to `/etc/wsl.conf`, then run `wsl --shutdown` in Windows PowerShell and reopen Ubuntu:

```ini
[boot]
systemd=true
```

### Redis

Bench does not use Redis on port 6379 for the site. `bench init` writes `config/redis_cache.conf` (port 13000) and `config/redis_queue.conf` (port 11000). `bench start` launches both. The `redis-server` package has to be installed because those processes are the Redis binary.

If the log says connection refused on 13000 or 11000:

```bash
cd ~/frappe-bench
redis-server config/redis_cache.conf --daemonize yes
redis-server config/redis_queue.conf --daemonize yes
redis-cli -p 13000 ping
redis-cli -p 11000 ping
```

`redis-cli ping` on the default port only checks the system instance. The site can still be down when that answers `PONG`.

### Node, Yarn, Python, and uv

- `node -v` must be v24.x. `nvm install 24 && nvm use 24`, then run `bench build` again.
- `yarn --version` must be classic 1.22 or newer (`1.x`). Yarn Berry (2+) does not work. `npm install -g yarn@1`.
- `python3.14 --version` or `uv python find 3.14` must be 3.14.x. `uv python install 3.14`.
- The bench virtualenv's pip must be 25.3 or newer: `~/frappe-bench/env/bin/python -m pip --version`.
- A blank desk with 404s for `/assets/...` means the build did not finish: `cd ~/frappe-bench && bench build && bench --site tvox_dev.localhost clear-cache`.
- `bench: command not found` means `~/.local/bin` is missing from `PATH`. Open a new terminal after `uv tool install frappe-bench`, or `export PATH="$HOME/.local/bin:$PATH"`.
- `No such file or directory: 'uv'` during `bench init` means the uv binary is missing. Install it with `curl -LsSf https://astral.sh/uv/install.sh | sh` and re-run. The script does this itself. If init stopped halfway, delete the incomplete directory (`rm -rf ~/frappe-bench`) when it has no `sites/*/site_config.json`, then run the script again.
- PDF generation uses Chromium. `cd ~/frappe-bench && bench setup-chrome`.

### Port 8000 from Windows

`bench start` serves the site on port 8000. Inside WSL:

```bash
curl -I http://127.0.0.1:8000
```

A response (200, or a redirect to `/login`) means the site is up. In a Windows browser, open http://localhost:8000. Current WSL2 forwards `localhost` into the distro.

If Windows cannot connect:

1. Confirm the curl above works in Ubuntu. If it does not, read the `bench start` log.
2. Run `hostname -I` in Ubuntu and open `http://<that-address>:8000` from Windows.
3. See whether Windows already has something on port 8000. To move the bench, edit the `web:` line in `~/frappe-bench/Procfile` to `bench serve --port 8001` and set `"webserver_port": 8001` in `sites/common_site_config.json`.
4. If you need a non-loopback bind, run `bench serve --host 0.0.0.0 --port 8000`.

### install-app tvox_dev

`App erpnext is not installed` means the site does not have ERPNext yet:

```bash
cd ~/frappe-bench
bench --site tvox_dev.localhost install-app erpnext
bench --site tvox_dev.localhost install-app tvox_dev
```

A failed `get-app` can leave `apps/tvox_dev` or a half-written `apps/tvox_dev`. Remove that directory and fetch again:

```bash
rm -rf ~/frappe-bench/apps/tvox_dev
cd ~/frappe-bench
bench get-app --branch main https://github.com/latiiLA/tvox_dev.git
```

## Developer mode

`scripts/setup_bench.sh` sets `developer_mode` on the bench and on the site. Confirm with:

```bash
cd ~/frappe-bench
bench --site tvox_dev.localhost list-apps
python3 -c 'import json; print(json.load(open("sites/tvox_dev.localhost/site_config.json")).get("developer_mode"))'
```

Replace `tvox_dev.localhost` with your `SITE_NAME`.
