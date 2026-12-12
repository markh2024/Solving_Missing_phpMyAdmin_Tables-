# Solving_Missing_phpMyAdmin_Tables-
Script to solve missing php tables where installlation package is incomplete 
# Solving Missing phpMyAdmin Tables

**MD Harrington --- Kent, London, UK**\
**Project:** `pmacorrection.sh` --- phpMyAdmin configuration-storage
setup\
**Platform tested:** openSUSE Tumbleweed, MariaDB, Apache, PHP and
phpMyAdmin\
**Script version:** 1.0

------------------------------------------------------------------------

## 1. Introduction

This document explains why the phpMyAdmin installation could be present
and accessible through Apache while its optional configuration-storage
database was incomplete or empty. It records the purpose and operation
of `pmacorrection.sh`, the repair process, the tests used during
development, and the Bash commands used to inspect and test individual
functions.

The central issue was not that Apache or PHP could not serve phpMyAdmin.
The issue was that phpMyAdmin's **configuration-storage tables** had not
been installed in the `phpmyadmin` database. Those tables support
additional features, including parts of the Designer interface.

The script was written to establish this storage layer safely without
editing phpMyAdmin's main configuration file. Connecting phpMyAdmin to
the storage database through `config.inc.php` is a separate follow-up
task.

## 2. Understanding the problem

### 2.1 phpMyAdmin can work while configuration storage is missing

There are two different things involved:

1.  **The phpMyAdmin application** --- PHP files served by Apache. This
    provides the web interface for administering MariaDB/MySQL
    databases.
2.  **The phpMyAdmin configuration-storage database** --- a database,
    conventionally named `phpmyadmin`, containing special tables
    conventionally prefixed with `pma__`.

The application can load and allow ordinary database administration even
when the configuration-storage tables are absent. Their absence does not
automatically mean Apache, PHP, MariaDB, or the phpMyAdmin application
itself is broken.

However, optional advanced features that rely on configuration storage
may be unavailable, incomplete, or unable to retain their settings.

### 2.2 Why the Designer is affected

phpMyAdmin's Designer provides a visual way to view tables and their
relationships. Depending on the phpMyAdmin version and configuration,
its additional capabilities can use configuration-storage tables to
retain information such as:

-   table positions and coordinates in the visual layout;
-   saved Designer pages or layouts;
-   relation metadata and display preferences;
-   other user-specific or application-specific settings.

If the relevant storage tables are missing, the Designer may be unable
to save or restore layout information, and some
configuration-storage-dependent features may be disabled or behave
incompletely.

**Important distinction:** the missing `pma__` tables do not themselves
create foreign keys or infer relationships between application tables.
Actual database relationships must be defined in the database schema.
phpMyAdmin's storage tables support phpMyAdmin's own metadata and
interface features.

### 2.3 What was found in this installation

The investigation established the following facts:

-   phpMyAdmin was installed and reachable through Apache.
-   MariaDB was installed, enabled and running.
-   The `phpmyadmin` database existed.
-   The `pma@localhost` control account already existed.
-   The control account already had restricted privileges on
    `phpmyadmin`.
-   The database contained no configuration-storage tables at the time
    of the check.
-   The packaged official SQL file was available at:

``` text
/usr/share/doc/packages/phpMyAdmin/sql/create_tables.sql
```

The SQL file was inspected before it was used. It contained the
phpMyAdmin table definitions, used `CREATE TABLE IF NOT EXISTS`, and did
not contain active `DROP`, `TRUNCATE`, or `DELETE` statements at the
start of a line. Its example account grant was commented out. The file
expected the control account to exist already.

This inspection mattered because the repair needed to add the missing
phpMyAdmin tables without damaging existing application databases.

## 3. Purpose and safety design of `pmacorrection.sh`

The script automates the configuration-storage setup. It is designed to
be launched as the ordinary desktop user, not by starting the whole
script with `sudo`. It requests administrative access with `sudo` only
for operations that require it.

Its main responsibilities are:

1.  Check the operating-system family and required tools.
2.  Check MariaDB installation and service state.
3.  Check OpenSSL and phpMyAdmin.
4.  Confirm that an administrative MariaDB connection works.
5.  prepare and verify the `pma` control-account password safely.
6.  Create the `phpmyadmin` database if it does not exist.
7.  grant the restricted permissions needed by phpMyAdmin.
8.  Locate and import the packaged phpMyAdmin `create_tables.sql` file.
9.  Verify that the expected 19 `pma__` tables exist.
10. Display the database, account, grants and password-file permissions.

The script deliberately does **not** edit
`/etc/phpMyAdmin/config.inc.php`. That file is left for a separately
reviewed configuration step.

### 3.1 Password handling

The script supports these recovery choices:

-   enter the existing password securely in the terminal;
-   import the password from a local file;
-   generate a new password, with an explicit confirmation before
    changing an existing MariaDB account;
-   cancel setup.

The password is not meant to be pasted into a chat or printed in
terminal output. Password input uses silent terminal reads. The script
verifies the candidate password by attempting a MariaDB connection using
a temporary client credentials file protected with mode `600`.

The persistent password file is:

``` text
~/.config/phpmyadmin/pma-control-password
```

The intended permissions are:

  ---------------------------------------------------------------------------
  Item                                             Mode Meaning
  ------------------------ ---------------------------- ---------------------
  `~/.config/phpmyadmin`                          `700` Only the owner can
                                                        access the directory

  `pma-control-password`                          `600` Only the owner can
                                                        read or write the
                                                        file
  ---------------------------------------------------------------------------

The temporary credentials file is removed after verification. The exit
cleanup function also removes a registered temporary password file and
unsets the password-related shell variables. Unsetting variables removes
their shell references; it should not be described as guaranteed secure
memory erasure.

### 3.2 Existing account protection

An existing `pma@localhost` account must not have its password silently
replaced. If a saved password exists, the script attempts to verify it.
If it is absent or rejected, the recovery menu is presented.

Choosing the generate/reset route is different from entering or
importing the existing password: it changes the MariaDB account password
and requires explicit confirmation. During the successful integration
run recorded here, the existing account password was authenticated and
retained.

### 3.3 Database permissions

The script assigns these privileges on the `phpmyadmin` database only:

``` sql
GRANT SELECT, INSERT, UPDATE, DELETE, ALTER
ON `phpmyadmin`.*
TO 'pma'@'localhost';
```

These permissions allow the control account to read and maintain
phpMyAdmin configuration-storage data. They do not grant the `pma`
account unrestricted access to every application database.

The script does not intentionally modify the separate
`eliteel5_x10website` database.

## 4. Flowchart --- script operation

The following Mermaid flowchart describes the high-level execution path.
The password recovery branch distinguishes using an existing password
from deliberately generating and applying a replacement.

``` mermaid
flowchart TD
    A([Start as normal user]) --> B[Detect distribution and check sudo access]
    B --> C[Check MariaDB package and service]
    C --> D[Check OpenSSL and phpMyAdmin]
    D --> E[Verify administrative MariaDB connection]
    E --> F{Does pma@localhost exist?}

    F -- Yes --> G{Is saved password file valid?}
    G -- Yes --> H[Load saved password]
    H --> I{Does MariaDB accept it?}
    I -- Yes --> M[Password verified]
    I -- No --> J[Open password recovery menu]
    G -- No --> J

    J --> K{Recovery choice}
    K -- Enter existing --> L[Read password silently]
    K -- Import file --> N[Read and validate selected file]
    K -- Generate new --> O[Generate secure random password]
    K -- Cancel --> X([Exit without continuing])

    L --> P[Verify password against MariaDB]
    N --> P
    P -- Accepted --> Q[Save password with restrictive permissions]
    P -- Rejected --> J
    O --> R[Ask explicit confirmation before reset]
    R -- Confirm --> S[Update pma account password]
    S --> T[Verify new password]
    T -- Accepted --> Q
    T -- Rejected --> X
    R -- Decline --> X

    F -- No --> U[Load or obtain password]
    U --> V[Create pma@localhost]
    V --> Q

    M --> W[Create database if absent and grant limited privileges]
    Q --> W
    W --> Y[Locate official create_tables.sql]
    Y --> Z[Import phpMyAdmin storage table definitions]
    Z --> AA{Are 19 pma__ tables present?}
    AA -- Yes --> AB[Verify database, account, grants and file modes]
    AA -- No --> AC([Report error and stop])
    AB --> AD([Setup complete; config.inc.php remains unchanged])
```

## 5. What the SQL import does

The script searches likely package locations for `create_tables.sql`. On
the tested openSUSE installation, the selected file was:

``` text
/usr/share/doc/packages/phpMyAdmin/sql/create_tables.sql
```

The import is performed using the MariaDB client. In the tested script,
the pipeline is:

``` bash
sudo cat "${PHPMYADMIN_SQL_FILE}" | sudo mariadb
```

`cat` reads the SQL file, and its output is piped to the MariaDB client.
The `sudo` on `cat` allows the file to be read if package-directory
permissions require it; `sudo` on `mariadb` provides the administrative
database connection. The script uses Bash `pipefail` so a failure in
either part of the pipeline is not silently hidden.

The SQL file itself selects the `phpmyadmin` database and creates the
storage tables using `CREATE TABLE IF NOT EXISTS`. This makes the table
creation repeatable for tables that already exist. It is still important
to inspect the vendor SQL file and understand its contents before
importing it.

The script then checks the table count in `information_schema`:

``` sql
SELECT COUNT(*)
FROM information_schema.tables
WHERE table_schema = 'phpmyadmin'
  AND LEFT(table_name, 5) = 'pma__';
```

For the packaged phpMyAdmin SQL file used in this project, the expected
count is 19. The script stops if the count does not match.

**Version consideration:** the expected count is tied to the SQL file
and phpMyAdmin version tested here. If a future package changes its
storage schema, the script's expected count and verification logic
should be reviewed against that package's official SQL file.

## 6. Testing Bash scripts properly

A reliable Bash development process uses several different kinds of
tests. No single command proves that a script is correct.

### 6.1 Syntax validation with `bash -n`

``` bash
bash -n pmacorrection.sh
```

-   `bash` runs the Bash interpreter.
-   `-n` tells Bash to read and parse the script without executing its
    commands.
-   `pmacorrection.sh` is the file being checked.

This catches many syntax problems, such as missing `fi`, `done`, `}`, or
incorrectly structured quotes. It does not prove that commands work,
that variables contain the right values, or that SQL succeeds.

A common combined check is:

``` bash
bash -n pmacorrection.sh && shellcheck pmacorrection.sh
```

The `&&` means ShellCheck runs only if the syntax check succeeds.

### 6.2 Static analysis with ShellCheck

``` bash
shellcheck pmacorrection.sh
```

ShellCheck analyses shell scripts and reports common mistakes and risky
patterns. Depending on the code, it can identify:

-   unquoted variable expansions;
-   suspicious word splitting and glob expansion;
-   incorrect tests and conditionals;
-   common pipeline and redirection problems;
-   variables that appear unused;
-   portability concerns and other likely defects.

A clean ShellCheck run is valuable, but it is not a runtime test. It
cannot prove that MariaDB accepts a password or that a SQL file imports
successfully.

### 6.3 Test individual functions in isolation

During development, individual functions were extracted and loaded into
the current Bash session for focused tests.

For example:

``` bash
source <(sed -n '/^prepare_pma_password()/,/^}/p' pmacorrection.sh)
```

This command is explained in detail in section 7. It loads the function
definition without executing the entire script's main setup sequence,
provided the selected text contains only the function definition.

Functions should be tested with controlled inputs and temporary test
files where possible. Do not experiment with password-reset functions
against a live account unless a real reset is explicitly intended.

### 6.4 Test return codes

Bash functions communicate success or failure through exit status:

-   `0` means success;
-   a non-zero value means failure.

For example:

``` bash
if check_pma_account; then
    echo "The account exists."
else
    echo "The account is missing or the check failed."
fi
```

The `if` statement tests the command's exit status, not whether it
prints a particular message.

To inspect a return code immediately after a command:

``` bash
check_pma_account
echo "$?"
```

`$?` contains the exit status of the most recently executed command. It
must be read immediately because the next command replaces it.

### 6.5 Integration testing

An integration test runs the script through its real sequence and checks
that the components work together. In this project it tested:

-   the installed MariaDB service;
-   the existing control account;
-   password authentication;
-   secure password-file creation;
-   database creation and grants;
-   SQL table import;
-   final verification.

A live integration test can change the system. Back up the script first,
understand the prompts, and never choose a password-reset option unless
that is the intended operation.

### 6.6 Back up before major edits

``` bash
cp -a pmacorrection.sh pmacorrection.sh.pre-full-integration
```

`cp` copies the file. `-a` preserves the file's mode and timestamps
where possible. The destination name identifies the checkpoint taken
before the full integration test.

Check the files:

``` bash
ls -l pmacorrection.sh*
```

`ls -l` displays file permissions, ownership, size and modification
time.

### 6.7 A practical testing sequence

For future changes, use this order:

``` bash
bash -n pmacorrection.sh
shellcheck pmacorrection.sh
```

Then test the changed function in isolation with safe test data. After
that, review the complete script and make a backup. Only then perform a
live integration test if the change needs one.

## 7. Understanding the `sed` command and process substitution

Consider this command:

``` bash
source <(sed -n '/^prepare_pma_password()/,/^}/p' pmacorrection.sh)
```

It combines three Bash features: `sed`, process substitution and
`source`.

### 7.1 The `sed` part

``` bash
sed -n '/^prepare_pma_password()/,/^}/p' pmacorrection.sh
```

-   `sed` is a stream editor. It reads text and can select, transform or
    edit lines.
-   `-n` suppresses the normal automatic printing of every input line.
-   `/^prepare_pma_password()/,/^}/` selects a range of lines.
-   `^` means the beginning of a line.
-   `prepare_pma_password()` is the starting pattern: the function
    declaration.
-   `,` separates the start and end patterns of the range.
-   `^}` is the ending pattern: a line beginning with the function's
    closing brace.
-   `p` prints the selected range.
-   `pmacorrection.sh` is the input file.

The result is the text of the function definition, from its declaration
through the first line matching the closing-brace pattern.

**Limitation:** this simple range expression assumes the function's
closing brace is on a line by itself. It is not a full Bash parser and
should not be treated as a universal way to extract arbitrarily nested
shell code. For this script's formatting, it was used as a convenient
development aid.

### 7.2 Process substitution: `<(...)`

In Bash:

``` bash
<(command)
```

runs the command and exposes its output through a temporary file-like
path, commonly implemented using a file descriptor or named pipe.

It allows another command to read the output as though it were a file.

In this example, the output from `sed` becomes the input source for
`source`.

### 7.3 The `source` command

``` bash
source <( ... )
```

`source` reads and executes the resulting Bash statements in the
**current shell**. The shorter Bash equivalent is:

``` bash
. <( ... )
```

When the selected text is a function definition, the function becomes
available in the current shell. It does not run merely because it has
been sourced.

This is useful for testing one function without running the whole
script, whose main body may install packages, change database settings
or request passwords.

**Caution:** only source text you trust. Sourcing a file executes its
shell commands in the current shell. If the selected range accidentally
includes executable top-level statements, those statements will run.

### 7.4 Extracting another function

For example:

``` bash
source <(sed -n '/^check_pma_account()/,/^}/p' pmacorrection.sh)
```

This selects and loads the `check_pma_account` function. The same
pattern can be used for other functions, changing the start pattern to
the exact function name.

### 7.5 Useful `sed` inspection commands

Print the first 40 lines:

``` bash
sed -n '1,40p' pmacorrection.sh
```

Print a known line range:

``` bash
sed -n '600,620p' pmacorrection.sh
```

Print a function and a fixed number of following lines:

``` bash
grep -n -A14 '^cleanup()' pmacorrection.sh
```

The last example uses `grep`; it is included here because it is a useful
companion to `sed`.

## 8. Understanding `grep` commands

`grep` searches text for a pattern and prints matching lines.

### 8.1 Find a function declaration

``` bash
grep -n '^prepare_pma_password()' pmacorrection.sh
```

-   `grep` searches the file.
-   `-n` includes the line number.
-   `^` anchors the pattern to the beginning of the line.
-   The function name identifies the declaration.
-   The filename is the file being searched.

Anchoring with `^` helps avoid matching comments or examples that
contain the same text elsewhere.

### 8.2 Find all references to a function

``` bash
grep -n 'prepare_pma_password' pmacorrection.sh
```

This finds both the function definition and any calls or comments
containing that name. It is useful for confirming where a function is
defined and where it is called.

### 8.3 Show context after a match

``` bash
grep -n -A14 '^cleanup()' pmacorrection.sh
```

-   `-A14` prints 14 lines **after** the matching line.
-   `-n` prints line numbers.
-   `^cleanup()` searches for the function declaration at the start of a
    line.

Related options:

  -----------------------------------------------------------------------
  Option                              Meaning
  ----------------------------------- -----------------------------------
  `-n`                                Show line numbers

  `-A 5`                              Show five lines after a match

  `-B 5`                              Show five lines before a match

  `-C 5`                              Show five lines before and after a
                                      match

  `-i`                                Ignore case differences

  `-E`                                Use extended regular expressions

  `-F`                                Treat the pattern as fixed text
                                      rather than a regular expression
  -----------------------------------------------------------------------

### 8.4 Search for a variable

``` bash
grep -n 'PHPMYADMIN_DIR' pmacorrection.sh
```

This finds where the variable is assigned and used. It is a quick way to
check whether a variable used in a later section has been defined
earlier.

### 8.5 Search for several related terms

``` bash
grep -nE 'CREATE TABLE|GRANT|DROP TABLE|TRUNCATE' pmacorrection.sh
```

`-E` enables extended regular expressions, allowing the `|` alternation
operator to mean "match this term or that term".

## 9. Understanding `type -t`

The Bash `type` builtin tells you how the shell interprets a command
name.

``` bash
type -t source
type -t sed
type -t grep
type -t declare
```

The `-t` option requests only the type classification, where applicable.
Possible results include:

  Result       Meaning
  ------------ -----------------------------------------
  `alias`      The name is an alias
  `keyword`    The name is a shell keyword
  `function`   The name refers to a shell function
  `builtin`    The name is a shell builtin
  `file`       The name resolves to an executable file
  no output    The name was not found

Examples:

``` bash
type -t source
type -t grep
type -t bash
```

On a typical Bash installation, `source` is a shell keyword, `grep`
resolves to an executable file, and `bash` resolves to an executable
file. Exact results can vary with aliases, functions, shell
configuration and the environment.

To see more detail about resolution, use:

``` bash
type source
type grep
type -a grep
```

`type -a` reports all matching definitions or paths rather than only the
first resolution.

## 10. Understanding `declare -p`

`declare` is a Bash builtin used to declare variables and functions and
to display variable attributes.

The `-p` option prints a variable declaration in a form that shows its
value and attributes.

For example:

``` bash
DB_NAME="phpmyadmin"
declare -p DB_NAME
```

Typical output:

``` text
declare -- DB_NAME="phpmyadmin"
```

This is useful when checking whether a variable is set and what value it
currently contains.

### 10.1 Inspect several variables

``` bash
declare -p DB_NAME DB_USER DB_HOST
```

This displays the declarations for the named variables.

### 10.2 Inspect exported variables

A variable marked for export may show an `x` attribute:

``` bash
export APP_MODE="test"
declare -p APP_MODE
```

### 10.3 Inspect arrays

``` bash
test_paths=(/usr/share/phpMyAdmin /usr/share/doc/phpmyadmin)
declare -p test_paths
```

The output identifies the variable as an indexed array and displays its
elements.

### 10.4 Important password-handling caution

Do not use `declare -p` on password variables in a shared terminal,
screenshots, logs or support messages. It prints the variable's value.
For sensitive variables, inspect only whether they are set, without
displaying the content:

``` bash
if [[ -n "${PMA_PASSWORD:-}" ]]; then
    echo "PMA_PASSWORD is set."
else
    echo "PMA_PASSWORD is empty or unset."
fi
```

The `${PMA_PASSWORD:-}` form safely expands to an empty string if the
variable is unset, which is helpful when `set -u` is enabled.

## 11. Other Bash constructs used by the script

### 11.1 `[[ ... ]]`

Bash's `[[ ... ]]` construct evaluates conditional expressions:

``` bash
if [[ -f "${PASSWORD_FILE}" ]]; then
    echo "Password file exists."
fi
```

`-f` tests whether the path exists and is a regular file.

Other useful tests include:

-   `-e` --- path exists;
-   `-r` --- readable;
-   `-w` --- writable;
-   `-x` --- executable;
-   `-d` --- directory exists;
-   `-n STRING` --- string is not empty;
-   `-z STRING` --- string is empty.

### 11.2 Quoting variables

``` bash
"${PASSWORD_FILE}"
```

Quoting prevents spaces and wildcard characters in a path from being
interpreted as word separators or filename patterns. Quoting variable
expansions is a core Bash safety habit.

### 11.3 `if ! command`

``` bash
if ! sudo mariadb -e "SELECT 1;"; then
    echo "MariaDB command failed."
fi
```

The `!` operator reverses the command's exit status. The body runs if
the command fails.

### 11.4 `&&`

``` bash
bash -n pmacorrection.sh && shellcheck pmacorrection.sh
```

The command on the right runs only if the command on the left succeeds.

### 11.5 `||`

``` bash
some_command || echo "The command failed."
```

The command on the right runs if the command on the left fails.

### 11.6 Here-documents

The script uses SQL here-documents:

``` bash
sudo mariadb <<SQL
SELECT 1;
SQL
```

`<<SQL` tells the shell to pass the following lines as standard input
until it reaches the terminating `SQL` marker. This is convenient for
multi-line SQL statements.

Because the delimiter is unquoted, shell variables inside the
here-document are expanded before the SQL is sent to MariaDB. That is
suitable for the script's fixed, internally defined database and account
names. It would require more care if arbitrary untrusted input were
inserted.

### 11.7 `set -Eeuo pipefail`

The script begins with:

``` bash
set -Eeuo pipefail
```

These options make Bash stricter:

-   `-e` --- exit on many unhandled command failures;
-   `-E` --- allow `ERR` traps to be inherited in more contexts;
-   `-u` --- treat expansion of an unset variable as an error;
-   `pipefail` --- a pipeline fails if a command in it fails, rather
    than reporting only the final command's status.

These options improve error detection, but they do not replace explicit
error handling and testing.

## 12. Successful integration-test record

The full integration run completed successfully on 12 December 2026.

The terminal output confirmed:

-   MariaDB was installed, enabled and running.
-   OpenSSL was installed and random generation worked.
-   phpMyAdmin was installed.
-   The administrative MariaDB connection worked.
-   The existing `pma@localhost` account was detected.
-   A password imported from a local file was accepted by MariaDB.
-   The password file was saved with directory mode `700` and file mode
    `600`.
-   The `phpmyadmin` database and restricted permissions were
    configured.
-   All 19 expected configuration-storage tables were installed.
-   Final database, account and grant checks succeeded.
-   phpMyAdmin's `config.inc.php` was not changed.

The final permission check showed:

``` text
drwx------ 700 /home/mark/.config/phpmyadmin
-rw------- 600 /home/mark/.config/phpmyadmin/pma-control-password
```

The grant check showed the intended restricted permissions on
`phpmyadmin.*`.

### 12.1 What remains to be done

The setup script prepares the database and control account. phpMyAdmin
must still be configured to use them.

The next stage is to review the existing phpMyAdmin configuration and
enable the appropriate configuration-storage settings in
`config.inc.php`. That stage should be handled separately, with a backup
of the configuration file and careful use of the exact table names
supplied by the installed phpMyAdmin version.

Do not assume that creating the storage tables automatically activates
Designer storage. The phpMyAdmin configuration must point to the correct
database, control user and table names.

## 13. Operational checklist

-   [x] Check MariaDB installation and service.
-   [x] Check OpenSSL.
-   [x] Check phpMyAdmin installation.
-   [x] Verify administrative MariaDB access.
-   [x] Verify existing control-account credentials.
-   [x] Save the password with restrictive file permissions.
-   [x] Create or confirm the `phpmyadmin` database.
-   [x] Apply restricted control-account grants.
-   [x] Import the official configuration-storage SQL file.
-   [x] Verify all 19 expected `pma__` tables.
-   [x] Verify final account, grants and password-file permissions.
-   [ ] Configure `config.inc.php` to use the storage database.
-   [ ] Test the Designer and other configuration-storage-dependent
    features in the browser.

------------------------------------------------------------------------

## 14. Conclusion

The problem was a missing phpMyAdmin configuration-storage layer, not a
failure of Apache to serve the phpMyAdmin application. The missing
`pma__` tables prevented phpMyAdmin from using the optional storage
facilities required by features such as persistent Designer layouts and
related settings.

`pmacorrection.sh` now automates the preparation of that storage layer
while protecting the existing control-account password, restricting
database permissions, importing the package-provided SQL definitions and
verifying the result.

The integration test completed successfully. The remaining work is to
connect phpMyAdmin's application configuration to the storage database
and test the Designer in the browser.

**Document prepared by:** MD Harrington --- Kent, London, UK
