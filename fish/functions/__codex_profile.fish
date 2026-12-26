function __codex_profile --argument-names profile
    set -l args $argv[2..-1]
    set -lx CODEX_HOME "$HOME/$profile"
    set -lx CODEX_SQLITE_HOME "$HOME/.codex"

    if test "$CODEX_HOME" != "$CODEX_SQLITE_HOME"
        command mkdir -p -m 700 -- "$CODEX_HOME"; or return
        for name in sessions archived_sessions thread-writer-locks
            set -l shared "$CODEX_SQLITE_HOME/$name"
            set -l local_path "$CODEX_HOME/$name"
            command mkdir -p -m 700 -- "$shared"; or return
            if not test -e "$local_path"; and not test -L "$local_path"
                command ln -sT -- "$shared" "$local_path"; or test "$local_path" -ef "$shared"; or return
            end
            if not test "$local_path" -ef "$shared"
                printf 'Codex session sharing requires %s to point to %s\n' "$local_path" "$shared" >&2
                return 1
            end
        end
    end

    # Resume by ID because the built-in picker filters threads by the signed-in account.
    if test (count $args) -eq 0; and test -f "$CODEX_SQLITE_HOME/state_5.sqlite"
        set -l thread_id (command python3 -c '
import sqlite3
import sys
from pathlib import Path

database = Path(sys.argv[1]) / "state_5.sqlite"
session_root = (database.parent / "sessions").resolve()
backups = tuple(Path.home().glob(".codex-*/session-backup-*/sessions"))
with sqlite3.connect(database.as_uri() + "?mode=ro", uri=True) as connection:
    threads = connection.execute("""
        SELECT id, rollout_path
        FROM threads
        WHERE cwd = ? AND archived = 0 AND source IN (?, ?)
          AND attached_thread_parent_id IS NULL
        ORDER BY updated_at_ms DESC, id DESC
    """, (str(Path.cwd()), "cli", "vscode"))
    for thread_id, rollout_path in threads:
        path = Path(rollout_path).resolve()
        if not path.is_relative_to(session_root):
            continue
        # A session that was open during setup may still be writing to its old store.
        filename = path.name.removesuffix(".zst")
        relative_path = path.with_name(filename).relative_to(session_root)
        if any((backup / relative_path).exists() for backup in backups):
            continue
        if path.with_name(filename).is_file() or path.with_name(filename + ".zst").is_file():
            print(thread_id)
            break
' "$CODEX_SQLITE_HOME"); or return
        if set -q thread_id[1]
            set args resume "$thread_id"
        end
    end

    # An already-running daemon may still use the account's old SQLite directory.
    set -l daemon_option
    if set -q __codex_profile_exec; or test "$CODEX_HOME" != "$CODEX_SQLITE_HOME"
        set daemon_option --no-daemon
        for arg in $args
            switch "$arg"
                case --remote '--remote=*' --no-daemon
                    set -e daemon_option
                    break
                case --
                    break
            end
        end
    end
    # Let Neovim manage the Codex process as its terminal job.
    if set -q __codex_profile_exec
        exec codex $daemon_option $args
    end
    command codex $daemon_option $args
end
