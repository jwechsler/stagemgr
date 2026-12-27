# Staff Users

!!! info "Required Role"
    Only **Administrators** can create, edit, and manage user accounts.

**Navigation:** Options > Administer Users

## Overview

Every person who uses Stagemgr's admin interface needs a user account. User accounts control login access, determine what features are available (via roles), and scope data visibility (via theater assignments).

For a detailed breakdown of what each role can do, see [User Roles & Permissions](../getting-started/user-roles.md).

## The Users List

The Administer Users page shows all user accounts in a searchable, paginated table with columns for:

- **Email** -- The user's login email address
- **Role and theaters** -- An **Administrator** or **Box Office** label for staff, and a label for each theater the user is assigned to
- **Status** -- Active or Inactive
- **Last Login** -- When the user last logged in
- **Actions** -- Edit and Destroy links

Use the search box to filter by email or name.

## Creating a User

1. Go to **Options > Administer Users**
2. Click **New User**
3. Fill in the form fields described below
4. Click **Create User**

## User Form Fields

### Email

The user's email address, which also serves as their login username. Must be unique and contain an `@` symbol. Maximum 100 characters.

### Status

| Status | Effect |
|--------|--------|
| **Active** | User can log in and access the system |
| **Inactive** | User cannot log in. Use this to disable accounts without deleting them. |

New accounts default to Active.

### Password / Password Confirmation

Set the user's password. Required when creating a new account. When editing an existing account, leave both fields blank to keep the current password unchanged.

Both fields must match.

### Role

A drop-down with the user's one role. Every user has exactly one.

| Role choice | Role Assigned | Access Level |
|-------------|--------------|-------------|
| **Theater user** | Theater User (Producer) | Limited access, scoped to assigned theaters |
| **Box office user** | Box Office | Day-to-day operations, all active theaters |
| **Administrator** | Administrator | Full access to everything |

### Associated Theaters

A multi-select list of all active theaters, shown only when the **Role** is **Theater user**. Select one or more theaters to associate with this user.

!!! note "Theater Assignment and Roles"
    Theater assignment applies to **Theater Users** (Producers) only. Theater Users can only see data -- productions, orders, patrons, reports -- for their assigned theaters, and a Theater User with no theaters sees no data. **Administrators** and **Box Office** staff work across all theaters, so the list is not shown for those roles.

!!! note "Resident Status"
    A Theater User assigned to an **active** theater whose class is **Resident Company**, **Co-production** or **Default** has resident status, which allows patron email addresses in the files they export. See [User Roles & Permissions](../getting-started/user-roles.md#resident-status).

## Editing a User

Click **Edit** next to any user in the list. You can change their email, role, status, theater assignments, and password. Changes take effect on the user's next page load or login.

## Deactivating vs Deleting Users

- **Deactivating** (setting Status to Inactive) is the recommended way to remove access. The user's account and all associated audit history is preserved.
- **Deleting** permanently removes the user account. Use this only for accounts created in error.

## Automatic Deactivation

An account nobody signs in to for **12 months** is set to Inactive automatically. A month before that, the user is emailed the date and a link to sign in. Signing in at any time before that date keeps the account active.

- **Administrators are exempt.** Their accounts stay active however long they go unused, so set them to Inactive yourself when someone leaves.
- An account that has never been used counts from the day it was created.
- No account is deactivated without a month's notice, even if it was already unused for longer than 12 months. The exception is an address that cannot be mailed, either because the mail service no longer delivers to it after earlier mail bounced or because it is not a valid address: that account is still deactivated a month later.
- To restore an account, edit the user and set Status back to **Active**. If the user has still not signed in by the next morning, they get a new warning and another month.

## Session Behavior

- Every admin page requires signing in
- Login sessions time out after **6 hours** of inactivity. The next page opened after that leads to the login page, and logging in returns to that page
- The dashboard shows login count, last login date/IP, and current login date/IP
- Users can change their own password via **My Account > Edit**
- A form sent from a page that is no longer current, such as one left open across a logout and a new login, is not processed. The page reloads with the message *Your page was out of date. Please try again.* Repeat the action from the reloaded page. When that page cannot be reloaded on its own, the message appears on the home page, or on the login page if you are not logged in
