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

## Session Behavior

- Every admin page requires signing in
- Login sessions time out after **6 hours** of inactivity. The next page opened after that leads to the login page, and logging in returns to that page
- The dashboard shows login count, last login date/IP, and current login date/IP
- Users can change their own password via **My Account > Edit**
