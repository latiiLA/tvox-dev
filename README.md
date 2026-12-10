# tvox

Development bench for Frappe and ERPNext with the `tvox` custom app. This repository is the Frappe app. It does not vendor Frappe or ERPNext.

## Version choice

Frappe and ERPNext are pinned to **`version-15`**.

Version 16 is the current stable release and is supported through 2029, but a new version-16 bench needs Python 3.14, Node.js 24, and MariaDB 11.8. Version 15 stays supported through the end of 2027, and it matches a WSL Ubuntu toolchain of Python 3.11–3.14 and Node.js 18+. Current `version-15` declares `requires-python >=3.11,<3.15`, so Python 3.10 is no longer accepted by the framework even though older version-15 docs mentioned it.

| App | Remote | Branch |
| --- | --- | --- |
| Frappe | https://github.com/frappe/frappe.git | `version-15` |
| ERPNext | https://github.com/frappe/erpnext.git | `version-15` |
| tvox | https://github.com/latiiLA/tvox-dev.git | `main` |

Those pins live in [`apps.json`](apps.json).

## Layout

The git root is the Frappe app, which is what `bench get-app` expects:

```text
tvox-dev/
  pyproject.toml          # project.name = "tvox"
  apps.json               # frappe, erpnext, and tvox branch pins
  scripts/setup_bench.sh
  tvox/
    hooks.py              # required_apps = ["erpnext"]
    modules.txt
    patches.txt
    tvox/                 # module package
```

`bench get-app https://github.com/latiiLA/tvox-dev` clones the repo as `apps/tvox-dev`, reads `name = "tvox"` from `pyproject.toml`, and renames the folder to `apps/tvox`. Install the app on a site with `bench --site <site> install-app tvox`.

ERPNext has to be installed on the site first. `required_apps` is enforced by `install-app`. `bench get-app --resolve-deps` looks up `tvox-dev/hooks.py` on GitHub (the repo name, not the Python package) and will not see `tvox/hooks.py`, so it will not install ERPNext for you. The setup script installs ERPNext before tvox.

## WSL Ubuntu setup

Use Ubuntu on WSL2. From that Ubuntu shell:

```bash
sudo apt update
sudo apt install -y \
  git curl ca-certificates wget build-essential pkg-config \
  python3-dev python3-pip python3-setuptools python3-venv python3-wheel \
  libffi-dev libssl-dev libmariadb-dev mariadb-server mariadb-client \
  redis-server redis-tools pipx cron xvfb libfontconfig1 libxrender1 libxext6 \
  xfonts-75dpi xfonts-base fonts-liberation libcairo2 libcairo2-dev \
  libpango-1.0-0 libpango1.0-dev libgdk-pixbuf-2.0-0 libgdk-pixbuf-2.0-dev \
  shared-mime-info libjpeg-dev zlib1g-dev
```

Install Node 20 (18 or newer is accepted; 20 is the usual match for version-15) and classic Yarn 1.x. Yarn 2+ does not work with bench.

```bash
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
# close and reopen the terminal, or: source ~/.bashrc
nvm install 20
nvm alias default 20
npm install -g yarn@1
node -v    # v20.x
yarn -v    # 1.x
```

`wkhtmltopdf` with patched Qt is what ERPNext print formats expect. The distro package often lacks that patch.

```bash
wget https://github.com/wkhtmltopdf/packaging/releases/download/0.12.6.1-3/wkhtmltox_0.12.6.1-3.jammy_amd64.deb
sudo apt install -y ./wkhtmltox_0.12.6.1-3.jammy_amd64.deb
wkhtmltopdf --version
```

Install bench and [uv](https://docs.astral.sh/uv/). Current bench releases create the virtualenv with `uv`.

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
pipx install frappe-bench
pipx ensurepath
# close and reopen the terminal, or: source ~/.bashrc
export PATH="$HOME/.local/bin:$PATH"
uv --version
bench --version

git clone https://github.com/latiiLA/tvox-dev.git
cd tvox-dev
cp .env.example .env
```

Edit `.env` and set `ADMIN_PASSWORD` and `DB_ROOT_PASSWORD`. Leave them quoted if they contain spaces or shell characters. `.env` is gitignored. The script also prompts when those variables are missing and stdin is a terminal.

```bash
chmod +x scripts/setup_bench.sh
./scripts/setup_bench.sh
```

The script reads the branches from `apps.json`, then:

1. Checks Python 3.11–3.14, Node 18+, Yarn 1.x, Redis, MariaDB `utf8mb4`, and wkhtmltopdf.
2. Runs `bench init --frappe-branch version-15` into `~/frappe-bench` (override with `BENCH_PATH`).
3. Runs `bench get-app` for ERPNext `version-15` and for this repo.
4. Creates the site from `SITE_NAME` (default suggestion `tvox.localhost` only when it prompts).
5. Installs ERPNext, then tvox, and turns on `developer_mode`.

Re-running the script skips a bench, app, site, or `install-app` that is already in place. It still checks MariaDB, Redis, and developer mode.

Start the bench:

```bash
cd ~/frappe-bench
bench start
```

Open http://127.0.0.1:8000 and log in as **Administrator** with the password from `.env`. From a browser on Windows, open http://localhost:8000.

### Same steps without the script

```bash
export PATH="$HOME/.local/bin:$PATH"
bench init \
  --python "$(command -v python3)" \
  --frappe-branch version-15 \
  --frappe-path https://github.com/frappe/frappe.git \
  ~/frappe-bench
cd ~/frappe-bench
bench set-config -g developer_mode 1
bench get-app --branch version-15 https://github.com/frappe/erpnext.git
bench get-app --branch main https://github.com/latiiLA/tvox-dev.git
bench new-site tvox.localhost \
  --db-root-password "$DB_ROOT_PASSWORD" \
  --admin-password "$ADMIN_PASSWORD"
bench --site tvox.localhost install-app erpnext
bench --site tvox.localhost install-app tvox
bench --site tvox.localhost set-config developer_mode 1
bench use tvox.localhost
bench build
bench start
```

`apps.json` also works with `bench init --apps_path` and with [frappe_docker](https://github.com/frappe/frappe_docker). Frappe itself is selected with `--frappe-branch` / `FRAPPE_BRANCH`, not by installing it a second time from the app list. For a Docker image build, pass an `apps.json` that contains only the ERPNext and tvox objects, and set:

```bash
FRAPPE_PATH=https://github.com/frappe/frappe
FRAPPE_BRANCH=version-15
```

```bash
jq 'map(select(.url | contains("github.com/frappe/frappe.git") | not))' apps.json > /tmp/apps.docker.json
```

## Where customizations go

Change this repo, not the `frappe` or `erpnext` checkouts inside the bench. After `get-app`, the bench copy is `~/frappe-bench/apps/tvox`. Commit there (or in a clone of `latiiLA/tvox-dev`) and push. DocTypes you create in developer mode are exported into that app.

To point the script at a branch other than `main`:

```bash
TVOX_BRANCH=my-branch ./scripts/setup_bench.sh
```

## Troubleshooting

### MariaDB charset or root login

`bench new-site` fails if the server charset is not `utf8mb4`. Ubuntu also makes `root@localhost` a unix-socket account, which shows up as `ERROR 1698 (28000): Access denied for user 'root'@'localhost'` when bench connects with a password.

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

### Node and Yarn

- `node -v` must be 18 or newer. If `bench build` dies inside `node-gyp` or an engine check on Node 22 or newer, `nvm install 20 && nvm use 20` and run `bench build` again.
- `yarn --version` must start with `1.`. If you have Yarn Berry, run `npm install -g yarn@1`.
- A blank desk with 404s for `/assets/...` means the build did not finish: `cd ~/frappe-bench && bench build && bench --site tvox.localhost clear-cache`.
- `bench: command not found` means `~/.local/bin` is missing from `PATH`. Open a new terminal after `pipx ensurepath`, or `export PATH="$HOME/.local/bin:$PATH"`.
- `No such file or directory: 'uv'` during `bench init` means the uv binary is missing. Install it with `curl -LsSf https://astral.sh/uv/install.sh | sh` and re-run. The script does this itself. If init stopped halfway, delete the incomplete directory (`rm -rf ~/frappe-bench`) when it has no `sites/*/site_config.json`, then run the script again.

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

### install-app tvox

`App erpnext is not installed` means the site does not have ERPNext yet:

```bash
cd ~/frappe-bench
bench --site tvox.localhost install-app erpnext
bench --site tvox.localhost install-app tvox
```

A failed `get-app` can leave `apps/tvox-dev` or a half-written `apps/tvox`. Remove that directory and fetch again:

```bash
rm -rf ~/frappe-bench/apps/tvox ~/frappe-bench/apps/tvox-dev
cd ~/frappe-bench
bench get-app --branch main https://github.com/latiiLA/tvox-dev.git
```

## Developer mode

`scripts/setup_bench.sh` sets `developer_mode` on the bench and on the site. Confirm with:

```bash
cd ~/frappe-bench
bench --site tvox.localhost list-apps
python3 -c 'import json; print(json.load(open("sites/tvox.localhost/site_config.json")).get("developer_mode"))'
```

Replace `tvox.localhost` with your `SITE_NAME`.
