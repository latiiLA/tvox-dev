#!/usr/bin/env bash
# Create a development Frappe bench with Frappe, ERPNext, and tvox_dev.
# Versions are read from apps.json (version-16).
# Passwords and the site name come from the environment or a prompt, never from this file.
# Prerequisite versions follow https://docs.frappe.io/framework/user/en/installation
# for Frappe v16: Python 3.14, Node.js 24, MariaDB 11.8, Redis 6+, Yarn 1.22+, pip 25.3+, uv.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPS_JSON="${APPS_JSON:-$ROOT/apps.json}"

if [[ -f "$ROOT/.env" ]]; then
	set -a
	# shellcheck disable=SC1091
	source "$ROOT/.env"
	set +a
fi

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

export PATH="${HOME}/.local/bin:${PATH}"
if [[ -s "${HOME}/.nvm/nvm.sh" ]]; then
	# shellcheck disable=SC1091
	source "${HOME}/.nvm/nvm.sh"
fi

have_systemd() {
	[[ -d /run/systemd/system ]] && systemctl is-system-running --quiet
}

require_sudo() {
	if sudo -n true 2>/dev/null; then
		return
	fi
	if [[ -t 0 ]]; then
		sudo -v
		return
	fi
	die "sudo is required to install packages and configure MariaDB. Re-run from a terminal, or install the packages listed in the README first."
}

prompt_secret() {
	local __name=$1 __label=$2 __value
	if [[ -n "${!__name:-}" ]]; then
		return
	fi
	if [[ ! -t 0 ]]; then
		die "${__name} is not set. Export it or add it to .env (see .env.example)."
	fi
	read -r -s -p "${__label}: " __value
	printf '\n'
	if [[ -z "${__value}" ]]; then
		die "${__name} cannot be empty"
	fi
	printf -v "${__name}" '%s' "${__value}"
}

reject_newlines() {
	local name=$1 value=$2
	if [[ "${value}" == *$'\n'* ]]; then
		die "${name} cannot contain newlines"
	fi
}

python_version_ok() {
	# Frappe version-16 pyproject: requires-python >=3.14,<3.15
	"$1" -c 'import sys; raise SystemExit(0 if sys.version_info[:2] == (3, 14) else 1)'
}

pick_python() {
	local candidate found
	for candidate in python3.14 python3; do
		if command -v "${candidate}" >/dev/null 2>&1 && python_version_ok "${candidate}"; then
			command -v "${candidate}"
			return 0
		fi
	done
	if command -v uv >/dev/null 2>&1; then
		found="$(uv python find 3.14 2>/dev/null || true)"
		if [[ -n "${found}" && -x "${found}" ]] && python_version_ok "${found}"; then
			printf '%s\n' "${found}"
			return 0
		fi
	fi
	return 1
}

version_at_least() {
	python3 -c 'import sys
def t(v):
    p = [int(x) for x in v.split(".") if x.isdigit()]
    while len(p) < 3:
        p.append(0)
    return tuple(p[:3])
raise SystemExit(0 if t(sys.argv[1]) >= t(sys.argv[2]) else 1)' "$1" "$2"
}

load_app_pins() {
	[[ -f "${APPS_JSON}" ]] || die "apps.json not found at ${APPS_JSON}"
	# shellcheck disable=SC1090
	eval "$(
		APPS_JSON="${APPS_JSON}" python3 - <<'PY'
import json, os, shlex
apps = json.load(open(os.environ["APPS_JSON"], encoding="utf-8"))
wanted = ("frappe", "erpnext", "tvox_dev")
found = {}
for app in apps:
    url = app["url"]
    branch = app["branch"]
    name = url.rstrip("/").rsplit("/", 1)[-1]
    if name.endswith(".git"):
        name = name[:-4]
    if name in wanted:
        found[name] = (url, branch)
missing = [name for name in wanted if name not in found]
if missing:
    raise SystemExit("apps.json is missing: " + ", ".join(missing))
mapping = {
    "frappe": ("FRAPPE_URL", "FRAPPE_BRANCH"),
    "erpnext": ("ERPNEXT_URL", "ERPNEXT_BRANCH"),
    "tvox_dev": ("TVOX_DEV_URL", "TVOX_DEV_BRANCH"),
}
for name, (url_var, branch_var) in mapping.items():
    url, branch = found[name]
    # Environment already sourced into this process wins when set on the python side
    # only for empty values. The shell applies overrides after eval.
    print(f"{url_var}={shlex.quote(url)}")
    print(f"{branch_var}={shlex.quote(branch)}")
PY
	)"
}

apply_pin_overrides() {
	# Keep explicit environment values. load_app_pins sets the defaults from apps.json;
	# re-apply anything the user exported before the script started.
	if [[ -n "${TVOX_DEV_URL_OVERRIDE:-}" ]]; then
		TVOX_DEV_URL="${TVOX_DEV_URL_OVERRIDE}"
	fi
	if [[ -n "${TVOX_DEV_BRANCH_OVERRIDE:-}" ]]; then
		TVOX_DEV_BRANCH="${TVOX_DEV_BRANCH_OVERRIDE}"
	fi
	if [[ -n "${FRAPPE_BRANCH_OVERRIDE:-}" ]]; then
		FRAPPE_BRANCH="${FRAPPE_BRANCH_OVERRIDE}"
	fi
	if [[ -n "${ERPNEXT_BRANCH_OVERRIDE:-}" ]]; then
		ERPNEXT_BRANCH="${ERPNEXT_BRANCH_OVERRIDE}"
	fi
}

capture_overrides() {
	# Save caller-provided overrides before apps.json fills the same names.
	TVOX_DEV_URL_OVERRIDE="${TVOX_DEV_URL:-}"
	TVOX_DEV_BRANCH_OVERRIDE="${TVOX_DEV_BRANCH:-}"
	FRAPPE_BRANCH_OVERRIDE="${FRAPPE_BRANCH:-}"
	ERPNEXT_BRANCH_OVERRIDE="${ERPNEXT_BRANCH:-}"
}

ensure_packages() {
	local packages=(
		git
		curl
		ca-certificates
		wget
		build-essential
		pkg-config
		python3-dev
		python3-pip
		python3-setuptools
		python3-venv
		python3-wheel
		libffi-dev
		libssl-dev
		redis-server
		redis-tools
		cron
		xvfb
		libfontconfig1
		libxrender1
		libxext6
		xfonts-75dpi
		xfonts-base
		fonts-liberation
		libcairo2
		libcairo2-dev
		libpango-1.0-0
		libpango1.0-dev
		libgdk-pixbuf-2.0-0
		libgdk-pixbuf-2.0-dev
		shared-mime-info
		libjpeg-dev
		zlib1g-dev
	)
	local missing=() pkg
	for pkg in "${packages[@]}"; do
		if ! dpkg -s "${pkg}" >/dev/null 2>&1; then
			missing+=("${pkg}")
		fi
	done
	if [[ ${#missing[@]} -eq 0 ]]; then
		log "System packages already installed"
		return
	fi
	require_sudo
	log "Installing system packages: ${missing[*]}"
	sudo DEBIAN_FRONTEND=noninteractive apt-get update
	sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing[@]}"
}

ensure_python_314() {
	local py
	if py="$(pick_python)"; then
		PYTHON="${py}"
		log "Python $("${PYTHON}" --version) (${PYTHON})"
		return
	fi
	log "Installing CPython 3.14 with uv (Frappe version-16 requires 3.14.x)"
	uv python install 3.14
	if ! py="$(pick_python)"; then
		die "uv did not provide a Python 3.14 interpreter"
	fi
	PYTHON="${py}"
	log "Python $("${PYTHON}" --version) (${PYTHON})"
}

ensure_node_24() {
	export PATH="${HOME}/.local/bin:${PATH}"
	if [[ -s "${HOME}/.nvm/nvm.sh" ]]; then
		# shellcheck disable=SC1091
		source "${HOME}/.nvm/nvm.sh"
	fi
	local node_major="" yarn_ver="" node_bin=""
	if command -v node >/dev/null 2>&1; then
		node_major="$(node -p "process.versions.node.split('.')[0]")"
	fi
	if [[ "${node_major}" != "24" ]]; then
		if ! type nvm >/dev/null 2>&1; then
			die "Node.js 24 is required. Install nvm, then: nvm install 24 && npm install -g yarn@1"
		fi
		log "Installing Node.js 24"
		nvm install 24
		nvm alias default 24
		nvm use 24
		hash -r || true
	fi
	if type nvm >/dev/null 2>&1; then
		node_bin="$(nvm which 24 2>/dev/null || true)"
		if [[ -n "${node_bin}" && -x "${node_bin}" ]]; then
			export PATH="$(dirname "${node_bin}"):${PATH}"
			hash -r || true
		fi
	fi
	node_major="$(node -p "process.versions.node.split('.')[0]")"
	[[ "${node_major}" == "24" ]] || die "Node.js $(node -v) is on PATH. Frappe version-16 needs Node.js 24."
	if ! command -v yarn >/dev/null 2>&1 || ! version_at_least "$(yarn --version)" "1.22" || [[ "$(yarn --version)" != 1.* ]]; then
		log "Installing classic Yarn 1.22 or newer"
		npm install -g yarn@1
		hash -r || true
	fi
	yarn_ver="$(yarn --version)"
	if [[ "${yarn_ver}" != 1.* ]] || ! version_at_least "${yarn_ver}" "1.22"; then
		die "Yarn ${yarn_ver} is not classic Yarn 1.22 or newer. Install it with: npm install -g yarn@1"
	fi
	log "Node $(node -v), Yarn ${yarn_ver}"
}

mariadb_server_version() {
	local raw=""
	if command -v mariadbd >/dev/null 2>&1; then
		raw="$(mariadbd --version 2>/dev/null || true)"
	elif command -v mysqld >/dev/null 2>&1; then
		raw="$(mysqld --version 2>/dev/null || true)"
	fi
	python3 -c 'import re,sys; m=re.search(r"(\d+\.\d+\.\d+)", sys.argv[1]); print(m.group(1) if m else "")' "${raw}"
}

stop_mariadb() {
	if sudo mysqladmin --silent ping >/dev/null 2>&1; then
		sudo mysqladmin shutdown >/dev/null 2>&1 || sudo killall mysqld mariadbd >/dev/null 2>&1 || true
		local _i
		for _i in $(seq 1 30); do
			if ! sudo mysqladmin --silent ping >/dev/null 2>&1; then
				return
			fi
			sleep 1
		done
		die "MariaDB did not stop"
	fi
}

ensure_mariadb_118() {
	local ver
	ver="$(mariadb_server_version)"
	if [[ -n "${ver}" ]] && version_at_least "${ver}" "11.8"; then
		log "MariaDB ${ver}"
		return
	fi
	require_sudo
	log "MariaDB ${ver:-is not installed}. Frappe version-16 needs MariaDB 11.8. Ubuntu 24.04 ships 10.11, so this adds the MariaDB 11.8 repository."
	stop_mariadb
	curl -fsSL https://r.mariadb.com/downloads/mariadb_repo_setup | sudo bash -s -- --mariadb-server-version="mariadb-11.8"
	sudo DEBIAN_FRONTEND=noninteractive apt-get update
	sudo DEBIAN_FRONTEND=noninteractive apt-get install -y mariadb-server mariadb-client libmariadb-dev
	start_mariadb
	ver="$(mariadb_server_version)"
	if [[ -z "${ver}" ]] || ! version_at_least "${ver}" "11.8"; then
		die "MariaDB ${ver:-unknown} is still older than 11.8"
	fi
	log "MariaDB ${ver}"
}

start_mariadb() {
	if sudo mysqladmin --silent ping >/dev/null 2>&1; then
		return
	fi
	require_sudo
	if have_systemd; then
		sudo systemctl enable --now mariadb
	else
		sudo mkdir -p /run/mysqld
		sudo chown mysql:mysql /run/mysqld
		sudo chmod 775 /run/mysqld
		if [[ ! -d /var/lib/mysql/mysql ]]; then
			log "Initializing MariaDB data directory"
			sudo mysql_install_db --user=mysql --datadir=/var/lib/mysql >/tmp/mysql_install_db.log
		fi
		log "Starting MariaDB without systemd"
		sudo mysqld_safe --datadir=/var/lib/mysql --user=mysql >/tmp/mysqld.log 2>&1 &
	fi
	local _i
	for _i in $(seq 1 60); do
		if sudo mysqladmin --silent ping >/dev/null 2>&1; then
			return
		fi
		sleep 1
	done
	die "MariaDB did not start. See /tmp/mysqld.log"
}

restart_mariadb() {
	require_sudo
	if have_systemd; then
		sudo systemctl restart mariadb
	else
		sudo mysqladmin shutdown >/dev/null 2>&1 || sudo killall mysqld mariadbd >/dev/null 2>&1 || true
		# Wait until the old server is gone so the next start can bind.
		local _i
		for _i in $(seq 1 30); do
			if ! sudo mysqladmin --silent ping >/dev/null 2>&1; then
				break
			fi
			sleep 1
		done
		start_mariadb
		return
	fi
	start_mariadb
}

ensure_mariadb_config() {
	require_sudo
	local conf="/etc/mysql/mariadb.conf.d/99-frappe.cnf"
	local tmp
	tmp="$(mktemp)"
	cat >"${tmp}" <<'EOF'
[mysqld]
character-set-client-handshake = FALSE
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci

[mysql]
default-character-set = utf8mb4
EOF
	if [[ ! -f "${conf}" ]] || ! cmp -s "${tmp}" "${conf}"; then
		log "Writing ${conf}"
		sudo mkdir -p "$(dirname "${conf}")"
		sudo cp "${tmp}" "${conf}"
		sudo chmod 644 "${conf}"
		rm -f "${tmp}"
		restart_mariadb
	else
		rm -f "${tmp}"
		start_mariadb
	fi

	local charset collation
	charset="$(sudo mysql -Nse "SHOW VARIABLES LIKE 'character_set_server'" | awk '{print $2}')"
	collation="$(sudo mysql -Nse "SHOW VARIABLES LIKE 'collation_server'" | awk '{print $2}')"
	[[ "${charset}" == "utf8mb4" ]] || die "character_set_server is '${charset}', expected utf8mb4. Check ${conf} and restart MariaDB."
	[[ "${collation}" == utf8mb4* ]] || die "collation_server is '${collation}', expected a utf8mb4 collation."
	log "MariaDB charset ${charset}, collation ${collation}"
}

ensure_mariadb_root_password() {
	require_sudo
	local escaped="${DB_ROOT_PASSWORD//\'/\'\'}"
	# Keep unix_socket so `sudo mysql` still works, and add password auth for bench.
	if ! sudo mysql <<SQL
ALTER USER 'root'@'localhost' IDENTIFIED VIA unix_socket OR mysql_native_password USING PASSWORD('${escaped}');
FLUSH PRIVILEGES;
SQL
	then
		log "Combined unix_socket/password auth failed; setting a password for root@localhost"
		sudo mysql <<SQL
ALTER USER 'root'@'localhost' IDENTIFIED BY '${escaped}';
FLUSH PRIVILEGES;
SQL
	fi
	local cnf quoted
	cnf="$(mktemp)"
	chmod 600 "${cnf}"
	# Quote for a MariaDB option file. The password is not written into the tvox_dev repo.
	quoted="${DB_ROOT_PASSWORD//\\/\\\\}"
	quoted="${quoted//\"/\\\"}"
	cat >"${cnf}" <<EOF
[client]
user=root
password="${quoted}"
protocol=TCP
host=127.0.0.1
EOF
	mysql --defaults-extra-file="${cnf}" -e "SELECT 1" >/dev/null
	rm -f "${cnf}"
	log "MariaDB root password authentication works"
}

ensure_redis() {
	if redis-cli ping 2>/dev/null | grep -q PONG; then
		log "Redis is responding on port 6379"
		return
	fi
	require_sudo
	if have_systemd; then
		sudo systemctl enable --now redis-server
	else
		log "Starting Redis without systemd"
		sudo redis-server --daemonize yes --bind 127.0.0.1 --port 6379 --protected-mode yes
	fi
	local _i
	for _i in $(seq 1 30); do
		if redis-cli ping 2>/dev/null | grep -q PONG; then
			log "Redis is responding on port 6379"
			return
		fi
		sleep 1
	done
	die "Redis did not start"
}

ensure_uv() {
	export PATH="${HOME}/.local/bin:${PATH}"
	if command -v uv >/dev/null 2>&1; then
		log "uv $(uv --version)"
		return
	fi
	log "Installing uv (bench uses it to create the virtualenv)"
	curl -LsSf https://astral.sh/uv/install.sh | sh
	export PATH="${HOME}/.local/bin:${PATH}"
	hash -r || true
	command -v uv >/dev/null 2>&1 || die "uv is not on PATH after install. Add ${HOME}/.local/bin to PATH."
	log "uv $(uv --version)"
}

ensure_bench_cli() {
	export PATH="${HOME}/.local/bin:${PATH}"
	if command -v bench >/dev/null 2>&1; then
		log "bench $(bench --version 2>/dev/null || true)"
		return
	fi
	log "Installing frappe-bench with uv"
	uv tool install frappe-bench
	hash -r || true
	export PATH="${HOME}/.local/bin:${PATH}"
	command -v bench >/dev/null 2>&1 || die "bench is not on PATH after uv tool install. Add ${HOME}/.local/bin to PATH."
	log "bench $(bench --version)"
}

bench_has_flag() {
	# $1 command, $2 flag. `bench init --help` works outside a bench.
	local help
	help="$(bench "$1" --help 2>&1 || true)"
	grep -q -- "$2" <<<"${help}"
}

init_bench() {
	if [[ -d "${BENCH_PATH}/apps/frappe" && -f "${BENCH_PATH}/sites/common_site_config.json" ]]; then
		local existing
		existing="$(git -C "${BENCH_PATH}/apps/frappe" rev-parse --abbrev-ref HEAD)"
		if [[ "${existing}" != "${FRAPPE_BRANCH}" ]]; then
			die "Bench at ${BENCH_PATH} is Frappe ${existing}. apps.json asks for ${FRAPPE_BRANCH}. Set BENCH_PATH to a new directory."
		fi
		log "Bench already exists at ${BENCH_PATH}"
		return
	fi
	if [[ -e "${BENCH_PATH}" ]]; then
		if [[ -d "${BENCH_PATH}/sites" ]] && find "${BENCH_PATH}/sites" -mindepth 2 -name site_config.json -print -quit | grep -q .; then
			die "${BENCH_PATH} exists but is not a complete bench, and it already contains a site. Remove it by hand or set BENCH_PATH to a new directory."
		fi
		log "Removing incomplete bench at ${BENCH_PATH}"
		rm -rf "${BENCH_PATH}"
	fi
	local py skip=()
	py="$(pick_python)" || die "Python 3.14 is required (Frappe version-16: requires-python >=3.14,<3.15)."
	log "Creating bench with ${py} and Frappe ${FRAPPE_BRANCH}"
	if bench_has_flag init --skip-assets; then
		skip+=(--skip-assets)
	fi
	bench init \
		"${skip[@]}" \
		--python "${py}" \
		--frappe-branch "${FRAPPE_BRANCH}" \
		--frappe-path "${FRAPPE_URL}" \
		"${BENCH_PATH}"
}

ensure_pip_version() {
	local pipver
	[[ -x "${BENCH_PATH}/env/bin/python" ]] || die "Bench virtualenv is missing at ${BENCH_PATH}/env"
	pipver="$("${BENCH_PATH}/env/bin/python" -m pip --version | awk '{print $2}')"
	version_at_least "${pipver}" "25.3" || die "bench pip is ${pipver}. Frappe version-16 needs pip 25.3 or newer."
	log "pip ${pipver}"
}

setup_backups() {
	if ! command -v crontab >/dev/null 2>&1; then
		log "crontab is not installed; skipping the backup schedule"
		return
	fi
	log "Ensuring the bench backup cron job"
	(
		cd "${BENCH_PATH}"
		bench setup backups
	)
}

ensure_global_developer_mode() {
	(
		cd "${BENCH_PATH}"
		bench set-config -g developer_mode 1
	)
}

get_one_app() {
	local folder=$1 url=$2 branch=$3 marker=$4
	if [[ -f "${BENCH_PATH}/apps/${folder}/${marker}" ]]; then
		log "App ${folder} is already in the bench"
		return
	fi
	local skip=()
	if bench_has_flag get-app --skip-assets; then
		skip+=(--skip-assets)
	fi
	log "bench get-app --branch ${branch} ${url}"
	(
		cd "${BENCH_PATH}"
		if bench_has_flag get-app --branch; then
			bench get-app "${skip[@]}" --branch "${branch}" "${url}"
		else
			bench get-app "${url}" --branch "${branch}"
		fi
	)
}

start_bench_redis() {
	local conf port
	for conf in "${BENCH_PATH}/config/redis_cache.conf" "${BENCH_PATH}/config/redis_queue.conf"; do
		[[ -f "${conf}" ]] || die "Missing ${conf}. bench init did not finish."
		port="$(awk '/^port / {print $2; exit}' "${conf}")"
		[[ -n "${port}" ]] || die "No port in ${conf}"
		if redis-cli -p "${port}" ping 2>/dev/null | grep -q PONG; then
			log "Bench Redis already listening on ${port}"
			continue
		fi
		log "Starting Redis from ${conf} on port ${port}"
		redis-server "${conf}" --daemonize yes
	done
}

site_exists() {
	[[ -f "${BENCH_PATH}/sites/${SITE_NAME}/site_config.json" ]]
}

app_installed_on_site() {
	local app=$1
	(
		cd "${BENCH_PATH}"
		bench --site "${SITE_NAME}" list-apps
	) | awk '{print $1}' | grep -qx "${app}"
}

create_site_if_needed() {
	if site_exists; then
		log "Site ${SITE_NAME} already exists"
		return
	fi
	log "Creating site ${SITE_NAME}"
	(
		cd "${BENCH_PATH}"
		args=(--admin-password "${ADMIN_PASSWORD}")
		if bench_has_flag new-site --db-root-password; then
			args+=(--db-root-password "${DB_ROOT_PASSWORD}")
		elif bench_has_flag new-site --mariadb-root-password; then
			args+=(--mariadb-root-password "${DB_ROOT_PASSWORD}")
		else
			die "This bench has no MariaDB root password option on new-site"
		fi
		# A TTY makes MariaDB setup ask for the super user even when the password
		# flag is set. /dev/null keeps new-site non-interactive.
		bench new-site "${SITE_NAME}" "${args[@]}" < /dev/null
		bench use "${SITE_NAME}"
	)
}

install_site_app() {
	local app=$1
	if app_installed_on_site "${app}"; then
		log "${app} is already installed on ${SITE_NAME}"
		return
	fi
	log "Installing ${app} on ${SITE_NAME}"
	(
		cd "${BENCH_PATH}"
		bench --site "${SITE_NAME}" install-app "${app}"
	)
}

enable_developer_mode() {
	(
		cd "${BENCH_PATH}"
		bench --site "${SITE_NAME}" set-config developer_mode 1
		bench --site "${SITE_NAME}" clear-cache
		bench use "${SITE_NAME}"
	)
	log "developer_mode is on for ${SITE_NAME}"
}

build_assets_if_needed() {
	if [[ -e "${BENCH_PATH}/sites/assets/erpnext" && -e "${BENCH_PATH}/sites/assets/tvox_dev" && -e "${BENCH_PATH}/sites/assets/frappe" ]]; then
		log "Assets already built"
		return
	fi
	log "Building assets"
	(
		cd "${BENCH_PATH}"
		bench build
	)
}

main() {
	[[ -f "${APPS_JSON}" ]] || die "Cannot find ${APPS_JSON}"
	capture_overrides
	load_app_pins
	apply_pin_overrides

	BENCH_PATH="${BENCH_PATH:-${HOME}/frappe-bench}"
	BENCH_PATH="$(realpath -m "${BENCH_PATH}")"
	case "${BENCH_PATH}" in
		"${ROOT}" | "${ROOT}"/*)
			die "BENCH_PATH (${BENCH_PATH}) is inside the tvox_dev repo. Use a directory outside ${ROOT}, such as \${HOME}/frappe-bench."
			;;
	esac

	if [[ -z "${SITE_NAME:-}" ]]; then
		if [[ ! -t 0 ]]; then
			die "SITE_NAME is not set. Export it or add it to .env (see .env.example)."
		fi
		local entered
		read -r -p "Site name [tvox_dev.localhost]: " entered
		SITE_NAME="${entered:-tvox_dev.localhost}"
	fi
	if [[ ! "${SITE_NAME}" =~ ^[A-Za-z0-9._-]+$ ]]; then
		die "SITE_NAME may only contain letters, digits, dots, underscores, and hyphens"
	fi

	prompt_secret ADMIN_PASSWORD "Frappe Administrator password"
	prompt_secret DB_ROOT_PASSWORD "MariaDB root password"
	reject_newlines ADMIN_PASSWORD "${ADMIN_PASSWORD}"
	reject_newlines DB_ROOT_PASSWORD "${DB_ROOT_PASSWORD}"

	log "Frappe ${FRAPPE_BRANCH} from ${FRAPPE_URL}"
	log "ERPNext ${ERPNEXT_BRANCH} from ${ERPNEXT_URL}"
	log "tvox_dev ${TVOX_DEV_BRANCH} from ${TVOX_DEV_URL}"
	log "Bench path ${BENCH_PATH}"
	log "Site ${SITE_NAME}"

	ensure_uv
	ensure_python_314
	ensure_node_24
	ensure_packages
	ensure_redis
	ensure_mariadb_118
	ensure_mariadb_config
	ensure_mariadb_root_password
	ensure_bench_cli
	init_bench
	ensure_pip_version
	setup_backups
	ensure_global_developer_mode
	get_one_app erpnext "${ERPNEXT_URL}" "${ERPNEXT_BRANCH}" "erpnext/hooks.py"
	get_one_app tvox_dev "${TVOX_DEV_URL}" "${TVOX_DEV_BRANCH}" "tvox_dev/hooks.py"
	if [[ ! -f "${BENCH_PATH}/apps/tvox_dev/tvox_dev/hooks.py" ]]; then
		die "tvox_dev did not land in ${BENCH_PATH}/apps/tvox_dev (expected tvox_dev/hooks.py from pyproject.toml name=tvox_dev)."
	fi
	start_bench_redis
	create_site_if_needed
	install_site_app erpnext
	install_site_app tvox_dev
	enable_developer_mode
	build_assets_if_needed

	cat <<EOF

Bench is ready.
  Path: ${BENCH_PATH}
  Site: ${SITE_NAME}
  Apps: frappe (${FRAPPE_BRANCH}), erpnext (${ERPNEXT_BRANCH}), tvox_dev (${TVOX_DEV_BRANCH})

Start it:
  cd ${BENCH_PATH}
  bench start

Then open http://127.0.0.1:8000
From Windows, open http://localhost:8000
Log in as Administrator with the password you supplied. It was not written into the tvox_dev repo.
EOF
}

main "$@"
