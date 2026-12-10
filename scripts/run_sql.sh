#!/bin/bash
# Run one or more SQL scripts against the KartNova MySQL server, substituting {{PROJECT_ROOT}}.
# Usage:  scripts/run_sql.sh sql/01_load.sql [more.sql ...]
# Connection (override with env vars):  KN_SOCKET (default ~/kartnova_mysql/mysql.sock), KN_USER (default root)
# To use your own server instead:  KN_MYSQL_ARGS="-h 127.0.0.1 -P 3306 -u root -p" scripts/run_sql.sh ...
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MYSQL=/usr/local/mysql/bin/mysql
ARGS=${KN_MYSQL_ARGS:-"--no-defaults -u${KN_USER:-root} -S ${KN_SOCKET:-$HOME/kartnova_mysql/mysql.sock}"}
for f in "$@"; do
  echo ">>> $f"
  sed "s#{{PROJECT_ROOT}}#$ROOT#g" "$f" | $MYSQL $ARGS --local-infile=1 --default-character-set=utf8mb4 -t
done
