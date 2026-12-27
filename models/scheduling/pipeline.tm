# Our nightly data pipeline has seven jobs: Extract, Validate, Transform, Load, Index, Report and Backup. The night is divided into stages numbered from 1.
#
# 1. The maintenance window has 5 stages.
# 2. We have two workers, so at most 2 jobs run in the same stage.
# 3. Validate only runs once Extract has finished.
# 4. Transform needs validated data.
# 5. Load comes after Transform.
# 6. Index and Report both need the data loaded first.
# 7. Backup must not run in the same stage as Load, because of disk contention.
# 8. Backup has to be finished by stage 2.
#
# Goal: The report should be ready as early as possible.

GLOBAL Jobs = (Extract, Validate, Transform, Load, Index, Report, Backup)
GLOBAL stage_count = 5
GLOBAL worker_count = 2
GLOBAL backup_deadline = 2

TABLE jobs
    KNOWN   Job       IN Jobs
    UNKNOWN Stage     IN 1..7

CONSTRAINT five_stages
    FOREACH j IN jobs
    MUSTBE j.Stage <= stage_count

CONSTRAINT max_two_jobs_per_stage
    FOREACH stage IN DOMAIN(jobs.Stage)
    MUSTBE COUNT(jobs[Stage = stage]) <= worker_count

CONSTRAINT validate_after_extract
    MUSTBE jobs[Job = Extract].Stage < jobs[Job = Validate].Stage

CONSTRAINT transform_after_validate
    MUSTBE jobs[Job = Validate].Stage < jobs[Job = Transform].Stage

CONSTRAINT load_after_transform
    MUSTBE jobs[Job = Transform].Stage < jobs[Job = Load].Stage

CONSTRAINT index_and_report_after_load
    FOREACH j IN jobs[Job IN (Index, Report)]
    MUSTBE jobs[Job = Load].Stage < j.Stage

CONSTRAINT backup_apart_from_load
    MUSTBE jobs[Job = Backup].Stage <> jobs[Job = Load].Stage

CONSTRAINT backup_by_stage_2
    MUSTBE jobs[Job = Backup].Stage <= backup_deadline

OBJECTIVE earliest_report
    MINIMIZE jobs[Job = Report].Stage
