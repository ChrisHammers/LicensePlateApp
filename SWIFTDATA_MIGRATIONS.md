# SwiftData migrations: the trap, and the rule that avoids it

Written 2026-12-29, after the progression build found the fault on a simulator.
The code this describes is `LicensePlateAppiOS/LicensePlateApp/Model/SchemaVersions.swift`.

## In one paragraph

The app kept old versions of its stored records as "frozen copies" beside the live ones.
SwiftData could not tell the copies apart from the live record, so it saw every version as the
same version. The first time a real upgrade was needed, the app stopped at launch. The fix is to
keep one version and let SwiftData upgrade the data file by itself. That works for the only kind
of change the app has ever made: adding a value that is optional or has a default.

## What the trap was

The arrangement up to commit `c097625b`:

- `SchemaVersion1` listed a frozen copy of the user record, written inside the version
  (`SchemaVersion1.AppUser`), without the newest value.
- `SchemaVersion2` listed the live `AppUser`.
- `AppMigrationPlan` named both versions and one stage between them.

The project rule in `CLAUDE.md` said to continue this way: freeze the present record under its
version, add a new version for each change.

Following that rule for the two new values of this build (ring and avatar color) gave three
versions: two frozen copies and the live record.

## What happened (measured, not inferred)

On the iPhone Air simulator, 2026-12-29:

1. A data file written by the previous build was put into the app's folder.
2. The new build, with three versions and two stages, was started.
3. The app stopped at launch. The reason line: **"Duplicate version checksums detected"**.

Cause: a class named `AppUser` inside `SchemaVersion1` and the live class `AppUser` have the
same record name for SwiftData. All copies resolved to the live class, so all versions had the
same content and the same checksum. A migration plan with two equal versions is refused.

A unit test did not catch it, and cannot: a test that writes a row of a frozen copy crashes
inside SwiftData for the same reason. Only a real old data file opened by a real new build shows it.

Also tried, did not help, do not retry: moving the live `AppUser` inside `SchemaVersion3`.

## Was the owner's tree affected?

Not today. A data file that is already at the newest version needs no upgrade, so the plan is
never run and the fault stays hidden. It would have appeared at the next change to a stored
record made by the old rule. This is my reading of the cause; I did not run the owner's tree
with an added version to prove it.

## The fix that is in the code now

```swift
enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaVersion3.self] }
    static var stages: [MigrationStage] { [] }
}
typealias CurrentSchema = SchemaVersion3
```

One version, no frozen copies, no stages. SwiftData compares the data file with the live
records and upgrades it by itself.

Checked the same day: the data file of the previous build opened in the new build and got its
two new columns. That file held no rows; the check with rows is still to do.

## The rule going forward

Yes, it can simply be avoided. For every change to a stored record (`@Model`):

1. **Only add.** A new value must be optional (`String?`) or have a default (`= 0`, `= false`).
2. **Never** rename a stored value, remove one, change its type, or make an optional one
   required. Leave an unused value in place.
3. **Raise the version number** in `SchemaVersions.swift` (3.0.0 becomes 4.0.0) and add one
   line to the file's header saying what was added. Do not add a second version to the plan.
4. **No frozen copies, no stages.** Never write a `@Model` class inside a version.
5. **Run the check before the build reaches a device:**

   ```bash
   .claude/tools/migration_open_check.sh <simulator id> <new .app> <folder with an old default.store>
   ```

   It prints `OPENED` or `CRASHED`. Keep a data file of the last build that testers have, with
   real rows in it, for this check.

## When a change cannot be "only add"

- **Before release:** testers reinstall (the project's pre-release rule), so the data file may
  simply start new.
- **After release:** it needs its own design. The usual way is a new record type with a new
  name, filled from the old one in code at first launch, and the old one left in place. Decide
  that case when it comes; nothing in the app needs it today.

## What to change elsewhere

- `CLAUDE.md`, section "SwiftData & schema": the line "Do not edit frozen `VersionedSchema`
  types. Any `@Model` change lands in a new schema version, advancing the versioned-schema
  tree" describes the old arrangement. Replace it with the rule above.
