## ADDED Requirements

### Requirement: Structural task changes refresh eligible scheduling
The system SHALL refresh eligible future schedule occurrences when a task is created, edited, or deleted. It SHALL preserve completed, skipped, postponed, and historical occurrences for audit purposes, subject to the task’s existing history-retention behavior.

#### Scenario: Creating a task schedules the remaining week
- **WHEN** the user creates a task during an active calendar week
- **THEN** the system makes the task eligible for pro-rated scheduling in the remaining days of that week

#### Scenario: Editing a task preserves completed history
- **WHEN** the user changes a task’s frequency or estimated duration
- **THEN** the system re-plans its automatically generated occurrences in the current planning week without deleting completion history or moving linked occurrences

#### Scenario: An edit cannot be saved
- **WHEN** an error prevents the task edit or its resulting schedule changes from being committed
- **THEN** neither change is committed and the user is informed

#### Scenario: Changing the daily limit
- **WHEN** the user changes the daily schedule limit
- **THEN** the system re-plans automatically generated occurrences in the current planning week while retaining linked occurrences and history

