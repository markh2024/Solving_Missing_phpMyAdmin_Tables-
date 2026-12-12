#!/usr/bin/env bash
#
# ============================================================
# pmacorrection.sh
# Version: 1.0
#
# Purpose:
# Configure phpMyAdmin configuration storage in MariaDB.
#
# Supported:
#   - openSUSE Tumbleweed / Leap
#   - Debian / Ubuntu
#
# Operations:
#   1. Check and install MariaDB server if required.
#   2. Check and start/enable MariaDB service.
#   3. Check and install OpenSSL if required.
#   4. Check and install phpMyAdmin if required.
#   5. Generate and securely store a control-user password.
#   6. Create/configure pma@localhost.
#   7. Create phpmyadmin database.
#   8. Assign database permissions.
#   9. Display verification results.
#
# Run as a normal user, NOT as root.

# to load a function of the script use this syntax 
# source <(sed -n '/^prepare_pma_password()/,/^}/p' pmacorrection.sh)
# source <(sed -n '/^verify_pma_password()/,/^}/p'  pmacorrection.sh)
# source <(sed -n '/^check_pma_account()/,/^}/p'  pmacorrection.sh)
# source <(sed -n '/^check_pma_account()/,/^}/p'  pmacorrection.sh)
# ============================================================

set -Eeuo pipefail

SCRIPT_NAME="pmacorrection.sh"
VERSION="1.0"

DB_NAME="phpmyadmin"
DB_USER="pma"
DB_HOST="localhost"

CONFIG_DIR="${HOME}/.config/phpmyadmin"
PASSWORD_FILE="${CONFIG_DIR}/pma-control-password"

TEMP_PASSWORD_FILE=""
PMA_PASSWORD=""
PMA_PASSWORD_ACTION=""

# ------------------------------------------------------------
# General functions
# ------------------------------------------------------------

pause_exit() {
    echo
    read -r -p "Press Enter to exit..."
    exit "${1:-0}"
}

cancel_setup() {
    echo
    echo "Setup cancelled by user."
    exit 0
}

ask_continue() {
    local answer

    while true; do
        read -r -p "$1 [Y/N]: " answer

        case "${answer,,}" in
            y|yes) return 0 ;;
            n|no)  cancel_setup ;;
            *) echo "Please enter Y or N." ;;
        esac
    done
}

error_exit() {
    echo
    echo "ERROR: $1"
    echo "Setup cannot continue safely."
    exit 1
}


# ------------------------------------------------------------
# Check whether the MariaDB control account exists
# ------------------------------------------------------------

check_pma_account() {
    local account_count

    account_count="$(sudo mariadb -NBe "
        SELECT COUNT(*)
        FROM mysql.user
        WHERE User = '${DB_USER}'
        AND Host = '${DB_HOST}';
    ")" || error_exit "Unable to check MariaDB control account."

    [[ "${account_count}" == "1" ]]
}


# ------------------------------------------------------------
# Check whether the password file exists and is valid
# ------------------------------------------------------------

check_password_file() {
    local stored_password=""

    if [[ ! -e "${PASSWORD_FILE}" ]]; then
        echo "PASSWORD_FILE_MISSING"
        return 1
    fi

    if [[ ! -f "${PASSWORD_FILE}" ]]; then
        echo "PASSWORD_FILE_INVALID"
        return 2
    fi

    if [[ ! -r "${PASSWORD_FILE}" ]]; then
        echo "PASSWORD_FILE_UNREADABLE"
        return 3
    fi

    IFS= read -r stored_password < "${PASSWORD_FILE}" || true

    if [[ "${stored_password}" =~ ^[a-f0-9]{64}$ ]]; then
        echo "PASSWORD_FILE_VALID"
        return 0
    fi

    echo "PASSWORD_FILE_INVALID"
    return 2
}

# ------------------------------------------------------------
# Load the MariaDB control password from its password file
# ------------------------------------------------------------

load_password_file() {
    local file_status

    if check_password_file >/dev/null; then
        IFS= read -r PMA_PASSWORD < "${PASSWORD_FILE}" ||
            return 2

        return 0
    else
        file_status=$?
        return "${file_status}"
    fi
}

# ------------------------------------------------------------
# Securely request the existing MariaDB control password
# ------------------------------------------------------------

request_password() {
    local first_entry=""
    local second_entry=""

    while true; do
        echo
        read -r -s -p "Enter the existing pma password: " first_entry
        echo

        if [[ ! "${first_entry}" =~ ^[a-f0-9]{64}$ ]]; then
            echo "ERROR: Password must contain 64 lowercase hexadecimal characters."
            continue
        fi

        read -r -s -p "Confirm the existing pma password: " second_entry
        echo

        if [[ "${first_entry}" != "${second_entry}" ]]; then
            echo "ERROR: Password entries do not match."
            continue
        fi

        PMA_PASSWORD="${first_entry}"

        unset first_entry second_entry

        echo "Password entered and confirmed successfully."
        return 0
    done
}

# ------------------------------------------------------------
# Import an existing MariaDB control password from another file
# ------------------------------------------------------------

import_password_file() {
    local source_file=""
    local imported_password=""

    echo
    read -r -p "Enter the path to the password file: " source_file

    if [[ ! -f "${source_file}" ]]; then
        echo "ERROR: Password file does not exist."
        return 1
    fi

    if [[ ! -r "${source_file}" ]]; then
        echo "ERROR: Password file is not readable."
        return 1
    fi

    IFS= read -r imported_password < "${source_file}" || true

    if [[ ! "${imported_password}" =~ ^[a-f0-9]{64}$ ]]; then
        echo "ERROR: Imported password has an invalid format."
        unset imported_password
        return 1
    fi

    PMA_PASSWORD="${imported_password}"

    unset imported_password

    echo "Password imported successfully."
    return 0
}

# ------------------------------------------------------------
# Generate a new secure MariaDB control password
# ------------------------------------------------------------

generate_password() {
    local generated_password=""

    if ! generated_password="$(openssl rand -hex 32)"; then
        echo "ERROR: Secure password generation failed."
        return 1
    fi

    if [[ ! "${generated_password}" =~ ^[a-f0-9]{64}$ ]]; then
        echo "ERROR: Generated password has an invalid format."
        return 1
    fi

    PMA_PASSWORD="${generated_password}"

    unset generated_password

    echo "New secure password generated successfully."
    return 0
}

# ------------------------------------------------------------
# Verify the MariaDB control account password
# ------------------------------------------------------------

verify_pma_password() {
    local credentials_file=""
    local mariadb_status=0

    if [[ ! "${PMA_PASSWORD}" =~ ^[a-f0-9]{64}$ ]]; then
        echo "ERROR: No valid password is available to verify."
        return 1
    fi

    credentials_file="$(mktemp)" ||
        error_exit "Unable to create temporary credentials file."

    chmod 600 "${credentials_file}" ||
        error_exit "Unable to protect temporary credentials file."

    {
        printf '[client]\n'
        printf 'user=%s\n' "${DB_USER}"
        printf 'password=%s\n' "${PMA_PASSWORD}"
        printf 'host=%s\n' "${DB_HOST}"
    } > "${credentials_file}" || {
        rm -f -- "${credentials_file}"
        error_exit "Unable to write temporary credentials file."
    }

    if mariadb \
        --defaults-extra-file="${credentials_file}" \
        --connect-timeout=5 \
        --batch \
        --skip-column-names \
        -e "SELECT 1;" >/dev/null 2>&1; then
        mariadb_status=0
    else
        mariadb_status=$?
    fi

    rm -f -- "${credentials_file}"

    if [[ "${mariadb_status}" -eq 0 ]]; then
        echo "VERIFIED: MariaDB accepted the pma password."
        return 0
    fi

    echo "FAILED: MariaDB rejected the pma password."
    return 1
}

# ------------------------------------------------------------
# Create the MariaDB control account if it does not exist
# ------------------------------------------------------------

create_pma_user() {
    if check_pma_account; then
        echo "EXISTS: MariaDB control account already exists."
        return 0
    fi

    if [[ ! "${PMA_PASSWORD}" =~ ^[a-f0-9]{64}$ ]]; then
        echo "ERROR: No valid password is available."
        return 1
    fi

    if ! sudo mariadb <<SQL
CREATE USER '${DB_USER}'@'${DB_HOST}'
    IDENTIFIED BY '${PMA_PASSWORD}';
SQL
    then
        echo "ERROR: Unable to create MariaDB control account."
        return 1
    fi

    if check_pma_account; then
        echo "CREATED: MariaDB control account successfully."
        return 0
    fi

    echo "ERROR: MariaDB control account creation could not be verified."
    return 1
}

# ------------------------------------------------------------
# Update the MariaDB control account password
# ------------------------------------------------------------

update_pma_user() {
    if ! check_pma_account; then
        echo "ERROR: MariaDB control account does not exist."
        return 1
    fi

    if [[ ! "${PMA_PASSWORD}" =~ ^[a-f0-9]{64}$ ]]; then
        echo "ERROR: No valid password is available."
        return 1
    fi

    echo
    echo "WARNING: This will change the existing MariaDB password."

    ask_continue "Are you absolutely sure you want to reset it?" ||
        return 1

    if ! sudo mariadb <<SQL
ALTER USER '${DB_USER}'@'${DB_HOST}'
    IDENTIFIED BY '${PMA_PASSWORD}';
SQL
    then
        echo "ERROR: MariaDB password update failed."
        return 1
    fi

    echo "Password updated. Checking the new credentials..."

    if verify_pma_password; then
        echo "SUCCESS: New MariaDB password verified."
        return 0
    fi

    echo "ERROR: New password authentication failed."
    return 1
}

# ------------------------------------------------------------
# Save the MariaDB control password securely
# ------------------------------------------------------------

save_password_file() {
    local temp_file=""

    if [[ ! "${PMA_PASSWORD}" =~ ^[a-f0-9]{64}$ ]]; then
        echo "ERROR: No valid password is available to save."
        return 1
    fi

    install -d -m 700 "${CONFIG_DIR}" ||
        error_exit "Unable to create password configuration directory."

    chmod 700 "${CONFIG_DIR}" ||
        error_exit "Unable to secure password configuration directory."

    temp_file="$(mktemp "${CONFIG_DIR}/.pma-password.XXXXXX")" ||
        error_exit "Unable to create temporary password file."

    if ! printf '%s\n' "${PMA_PASSWORD}" > "${temp_file}"; then
        rm -f -- "${temp_file}"
        error_exit "Unable to write password file."
    fi

    chmod 600 "${temp_file}" || {
        rm -f -- "${temp_file}"
        error_exit "Unable to protect password file."
    }

    if ! mv -f -- "${temp_file}" "${PASSWORD_FILE}"; then
        rm -f -- "${temp_file}"
        error_exit "Unable to install password file."
    fi

    echo "Password saved securely."
    return 0
}

# ------------------------------------------------------------
# Password recovery menu
# ------------------------------------------------------------

# ------------------------------------------------------------
# Password recovery menu
# ------------------------------------------------------------

password_recovery_menu() {
    local choice=""

    while true; do
        echo
        echo "================================================"
        echo " phpMyAdmin MariaDB Password Recovery"
        echo "================================================"
        echo
        echo "1. Enter the existing password securely"
        echo "2. Import password from another file"
        echo "3. Generate a new password"
        echo "4. Cancel setup"
        echo

        read -r -p "Select an option [1-4]: " choice

        case "${choice}" in
            1)
                if request_password; then
                    PMA_PASSWORD_ACTION="existing"
                    return 0
                fi
                ;;

            2)
                if import_password_file; then
                    PMA_PASSWORD_ACTION="import"
                    return 0
                fi
                ;;

            3)
                if generate_password; then
                    PMA_PASSWORD_ACTION="generate"
                    return 0
                fi
                ;;

            4)
                PMA_PASSWORD=""
                PMA_PASSWORD_ACTION=""
                echo "Password recovery cancelled."
                return 1
                ;;

            *)
                echo "Invalid selection. Please choose 1, 2, 3 or 4."
                ;;
        esac
    done
}

# ------------------------------------------------------------
# Prepare and verify the MariaDB control account password
# ------------------------------------------------------------

prepare_pma_password() {
    local file_status=0

    PMA_PASSWORD=""
    PMA_PASSWORD_ACTION=""

    # --------------------------------------------------------
    # Check whether the MariaDB account already exists
    # --------------------------------------------------------

    if check_pma_account; then

        echo
        echo "Existing MariaDB control account detected."

        # Try the saved password first.
        if check_password_file >/dev/null; then

            if load_password_file && verify_pma_password; then
                PMA_PASSWORD_ACTION="saved"
                echo "Existing credentials successfully verified."
                return 0
            fi

            echo "WARNING: Saved password was not accepted."
            PMA_PASSWORD=""
        else
            file_status=$?

            case "${file_status}" in
                1)
                    echo "No saved password file was found."
                    ;;
                2)
                    echo "The saved password file is invalid."
                    ;;
                3)
                    echo "The saved password file is unreadable."
                    ;;
            esac
        fi

        # Recover credentials for the existing account.
        while true; do

            if ! password_recovery_menu; then
                return 1
            fi

            case "${PMA_PASSWORD_ACTION}" in

                existing|import)
                    if verify_pma_password; then
                         save_password_file ||
                          error_exit "Unable to save the password file."
                          return 0
                    fi

                    echo "Please try another password or recovery option."
                    PMA_PASSWORD=""
                    PMA_PASSWORD_ACTION=""
                    ;;

                generate)
                    if update_pma_user; then
                        save_password_file ||
                         error_exit "Unable to save the password file."
                         return 0
                    fi

                    PMA_PASSWORD=""
                    PMA_PASSWORD_ACTION=""
                    return 1
                    ;;

            esac
        done

    # --------------------------------------------------------
    # MariaDB account does not exist
    # --------------------------------------------------------

    else

        echo
        echo "MariaDB control account does not exist."

        if check_password_file >/dev/null; then
            load_password_file ||
                error_exit "Unable to load saved password."

        else
            file_status=$?

            if [[ "${file_status}" -eq 1 ]]; then
                echo "No saved password is available."
                generate_password ||
                    error_exit "Unable to generate password."
                PMA_PASSWORD_ACTION="generate"
            else
                echo "Password file requires recovery."

                password_recovery_menu ||
                    return 1
            fi
        fi

        # Create the missing account.
        if create_pma_user; then
            save_password_file ||
             error_exit "Unable to save the password file."
             return 0
        fi

        return 1
    fi
}

cleanup() {
    if [[ -n "${TEMP_PASSWORD_FILE}" &&
          -f "${TEMP_PASSWORD_FILE}" ]]; then
        rm -f -- "${TEMP_PASSWORD_FILE}"
    fi

    unset PMA_PASSWORD
    unset PMA_PASSWORD_ACTION
    unset TEMP_PASSWORD_FILE
}

trap cleanup EXIT

# ------------------------------------------------------------
# Introduction
# ------------------------------------------------------------

clear

echo "============================================================"
echo "       phpMyAdmin Configuration Storage Setup"
echo "                     ${SCRIPT_NAME}"
echo "                       Version ${VERSION}"
echo "============================================================"
echo
echo "PURPOSE"
echo "-------"
echo "This utility configures phpMyAdmin's configuration storage"
echo "database in MariaDB."
echo
echo "It creates:"
echo "  Database:       ${DB_NAME}"
echo "  Control user:   ${DB_USER}@${DB_HOST}"
echo
echo "It also:"
echo "  - Generates a secure random password."
echo "  - Saves the password in a protected local file."
echo "  - Assigns restricted database permissions."
echo "  - Checks and reports the resulting configuration."
echo
echo "REQUIREMENTS"
echo "------------"
echo "  - MariaDB server"
echo "  - OpenSSL"
echo "  - phpMyAdmin"
echo "  - sudo administrative access"
echo "  - systemd service management"
echo
echo "Missing packages can be installed with your approval."
echo "Apache and PHP configuration are not changed by this tool."
echo
echo "No website databases are intentionally modified."
echo
echo "============================================================"

ask_continue "Would you like to begin the prerequisite checks?"

# ------------------------------------------------------------
# Operating system detection
# ------------------------------------------------------------

if [[ ! -r /etc/os-release ]]; then
    error_exit "Cannot identify the Linux distribution."
fi

# shellcheck disable=SC1091
source /etc/os-release

OS_ID="${ID:-unknown}"

case "${OS_ID}" in
    opensuse*|sles)
        DISTRO_FAMILY="opensuse"
        MARIADB_PACKAGE="mariadb"
        OPENSSL_PACKAGE="openssl"
        PHPMYADMIN_PACKAGE="phpMyAdmin"
        ;;
    debian|ubuntu)
        DISTRO_FAMILY="debian"
        MARIADB_PACKAGE="mariadb-server"
        OPENSSL_PACKAGE="openssl"
        PHPMYADMIN_PACKAGE="phpmyadmin"
        ;;
    *)
        error_exit "Unsupported distribution: ${OS_ID}"
        ;;
esac

echo
echo "Detected distribution: ${PRETTY_NAME:-$OS_ID}"

# ------------------------------------------------------------
# Check execution permissions and required utilities
# ------------------------------------------------------------

if [[ "${EUID}" -eq 0 ]]; then
    error_exit "Please run this script as your normal user, not root."
fi

for command in sudo systemctl; do
    command -v "${command}" >/dev/null 2>&1 ||
        error_exit "Required command not found: ${command}"
done

echo
echo "Checking sudo administrative access..."

sudo -v ||
    error_exit "Unable to obtain sudo privileges."

# ------------------------------------------------------------
# Package management functions
# ------------------------------------------------------------

package_installed() {
    local package="$1"
    local package_status

    if [[ "${DISTRO_FAMILY}" == "opensuse" ]]; then
        rpm -q "${package}" >/dev/null 2>&1
    else
        package_status="$(dpkg-query -W -f='${Status}' \
            "${package}" 2>/dev/null || true)"

        [[ "${package_status}" == *"install ok installed"* ]]
    fi
}

install_package() {
    local package="$1"

    echo
    echo "Installing package: ${package}"

    if [[ "${DISTRO_FAMILY}" == "opensuse" ]]; then
        sudo zypper install -y "${package}"
    else
        sudo apt-get install -y "${package}"
    fi
}

ensure_package() {
    local description="$1"
    local package="$2"

    echo
    echo "Checking ${description}..."

    if package_installed "${package}"; then
        echo "FOUND: ${description} is installed."
        return 0
    fi

    echo "MISSING: ${description} is not installed."
    ask_continue "Would you like to install ${description}?"

    install_package "${package}" ||
        error_exit "Installation failed: ${description}"

    package_installed "${package}" ||
        error_exit "${description} installation could not be verified."

    echo "VERIFIED: ${description} is installed."
}

# ------------------------------------------------------------
# 1. MariaDB server check
# ------------------------------------------------------------

echo
echo "============================================================"
echo "1. MARIADB SERVER CHECK"
echo "============================================================"

ensure_package "MariaDB server" "${MARIADB_PACKAGE}"

# ------------------------------------------------------------
# 1b. MariaDB service check
# ------------------------------------------------------------

echo
echo "Checking MariaDB service..."

SERVICE_UNIT="$(systemctl list-unit-files \
    mariadb.service --no-legend || true)"

if [[ -z "${SERVICE_UNIT}" ]]; then
    error_exit "MariaDB service unit was not found."
fi

SERVICE_ACTIVE=0
SERVICE_ENABLED=0

systemctl is-active --quiet mariadb.service &&
    SERVICE_ACTIVE=1

systemctl is-enabled --quiet mariadb.service &&
    SERVICE_ENABLED=1

if [[ "${SERVICE_ACTIVE}" -eq 1 &&
      "${SERVICE_ENABLED}" -eq 1 ]]; then

    echo "MariaDB service is enabled and running."

else
    echo
    echo "MariaDB service status:"

    [[ "${SERVICE_ACTIVE}" -eq 1 ]] &&
        echo "  Running: YES" ||
        echo "  Running: NO"

    [[ "${SERVICE_ENABLED}" -eq 1 ]] &&
        echo "  Enabled at boot: YES" ||
        echo "  Enabled at boot: NO"

    ask_continue "Enable MariaDB at boot and start the service now?"

    sudo systemctl enable --now mariadb.service ||
        error_exit "Unable to enable/start MariaDB."

    systemctl is-active --quiet mariadb.service ||
        error_exit "MariaDB is not running."

    systemctl is-enabled --quiet mariadb.service ||
        error_exit "MariaDB is not enabled."

    echo "VERIFIED: MariaDB is enabled and running."
fi

# ------------------------------------------------------------
# 2. OpenSSL check
# ------------------------------------------------------------

echo
echo "============================================================"
echo "2. OPENSSL CHECK"
echo "============================================================"

ensure_package "OpenSSL" "${OPENSSL_PACKAGE}"

command -v openssl >/dev/null 2>&1 ||
    error_exit "OpenSSL command is unavailable."

openssl rand -hex 32 >/dev/null ||
    error_exit "OpenSSL random password generation failed."

echo "VERIFIED: OpenSSL random generation works."

# ------------------------------------------------------------
# 3. phpMyAdmin check
# ------------------------------------------------------------

echo
echo "============================================================"
echo "3. PHPMYADMIN CHECK"
echo "============================================================"

ensure_package "phpMyAdmin" "${PHPMYADMIN_PACKAGE}"

if [[ -d /usr/share/phpMyAdmin ]]; then
    PHPMYADMIN_DIR="/usr/share/phpMyAdmin"
elif [[ -d /usr/share/phpmyadmin ]]; then
    PHPMYADMIN_DIR="/usr/share/phpmyadmin"
else
    error_exit "phpMyAdmin installation directory was not found."
fi

echo "VERIFIED: phpMyAdmin directory:"
echo "${PHPMYADMIN_DIR}"

# ------------------------------------------------------------
# 4. MariaDB administrative connection check
# ------------------------------------------------------------

echo
echo "============================================================"
echo "4. MARIADB CONNECTION CHECK"
echo "============================================================"

if ! sudo mariadb -NBe "SELECT VERSION();" >/dev/null 2>&1; then
    error_exit "MariaDB administrative connection failed."
fi

echo "VERIFIED: Administrative MariaDB connection works."

echo
echo "============================================================"
echo "5. PASSWORD PREPARATION AND VERIFICATION"
echo "============================================================"

if ! prepare_pma_password; then
    cancel_setup
fi

echo "Control account password is ready."

# ------------------------------------------------------------
# 6. Database and configuration-storage table setup
# ------------------------------------------------------------

echo
echo "============================================================"
echo "6. MARIADB DATABASE AND TABLE CONFIGURATION"
echo "============================================================"

echo "Creating the phpMyAdmin database if necessary..."

if ! sudo mariadb <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\`
    DEFAULT CHARACTER SET utf8
    COLLATE utf8_bin;

GRANT SELECT, INSERT, UPDATE, DELETE, ALTER
    ON \`${DB_NAME}\`.*
    TO '${DB_USER}'@'${DB_HOST}';
SQL
then
    error_exit "MariaDB database and permission configuration failed."
fi

echo "Database and restricted permissions configured."

# ------------------------------------------------------------
# Import official phpMyAdmin configuration-storage tables
# ------------------------------------------------------------

echo
echo "Installing phpMyAdmin configuration-storage tables..."

PHPMYADMIN_SQL_FILE=""

for candidate in \
    "${PHPMYADMIN_DIR}/sql/create_tables.sql" \
    "/usr/share/doc/packages/phpMyAdmin/sql/create_tables.sql" \
    "/usr/share/doc/phpmyadmin/sql/create_tables.sql" \
    "/usr/share/phpmyadmin/sql/create_tables.sql"
do
    if [[ -f "${candidate}" && -r "${candidate}" ]]; then
        PHPMYADMIN_SQL_FILE="${candidate}"
        break
    fi
done

if [[ ! -f "${PHPMYADMIN_SQL_FILE}" || ! -r "${PHPMYADMIN_SQL_FILE}" ]]; then
    error_exit "phpMyAdmin configuration-storage SQL file is missing or unreadable."
fi

if ! sudo cat "${PHPMYADMIN_SQL_FILE}" | sudo mariadb; then
    error_exit "phpMyAdmin configuration-storage table installation failed."
fi

echo "SUCCESS: phpMyAdmin configuration-storage tables installed."

echo
echo "Verifying phpMyAdmin configuration-storage tables..."

PMA_TABLE_COUNT="$(sudo mariadb -NBe "
    SELECT COUNT(*)
    FROM information_schema.tables
    WHERE table_schema = '${DB_NAME}'
    AND LEFT(table_name, 5) = 'pma__';
")" || error_exit "Unable to verify configuration-storage tables."

if [[ ! "${PMA_TABLE_COUNT}" =~ ^[0-9]+$ ]]; then
    error_exit "Invalid table count returned by MariaDB."
fi

if [[ "${PMA_TABLE_COUNT}" -ne 19 ]]; then
    error_exit "Expected 19 phpMyAdmin tables, but found ${PMA_TABLE_COUNT}."
fi

echo "VERIFIED: All 19 phpMyAdmin configuration-storage tables exist."


# ------------------------------------------------------------
# 7. Verification
# ------------------------------------------------------------

echo
echo "============================================================"
echo "7. CONFIGURATION VERIFICATION"
echo "============================================================"

if ! sudo mariadb <<SQL
SELECT 'DATABASE CHECK' AS 'Verification';

SELECT SCHEMA_NAME
FROM information_schema.SCHEMATA
WHERE SCHEMA_NAME = '${DB_NAME}';

SELECT 'CONTROL USER CHECK' AS 'Verification';

SELECT User, Host
FROM mysql.user
WHERE User = '${DB_USER}'
AND Host = '${DB_HOST}';

SELECT 'GRANTS CHECK' AS 'Verification';

SHOW GRANTS FOR '${DB_USER}'@'${DB_HOST}';
SQL
then
    error_exit "Final MariaDB configuration verification failed."
fi

echo
echo "Password storage permissions:"
stat -c '%A %a %n' "${CONFIG_DIR}" "${PASSWORD_FILE}"

# ------------------------------------------------------------
# Completion
# ------------------------------------------------------------

echo
echo "============================================================"
echo "       PHPMYADMIN STORAGE SETUP COMPLETED"
echo "============================================================"
echo
echo "Database:       ${DB_NAME}"
echo "Control user:   ${DB_USER}@${DB_HOST}"
echo "Password file:  ${PASSWORD_FILE}"
echo
echo "The next step is to configure phpMyAdmin's"
echo "config.inc.php file to use this storage database."
echo
echo "No phpMyAdmin configuration file has been changed."
echo
echo "Thank you for using ${SCRIPT_NAME}."
echo "============================================================"
