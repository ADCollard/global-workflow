# GSI–JEDI scientific configuration consolidation (incremental)

This change preserves the Rocoto task graph, FileHandler staging, and existing default scientific settings. It extends the existing `gsibec_config.py` staged-file synchronizer and exposes three **optional** common settings:

| Environment variable | GSI target | JEDI GSIBEC target | Existing fallback |
|---|---|---|---|
| `ANALYSIS_BETA_S0` | `&HYBRID_ENSEMBLE beta_s0` | `&HYBRID_ENSEMBLE beta_s0` | GSI 0.125; JEDI original FIX namelist |
| `ANALYSIS_TLNMC_OPTION` | `&STRONGOPTS tlnmc_option` | `&STRONGOPTS tlnmc_option` | GSI 2; JEDI original FIX namelist |
| `ANALYSIS_NVMODES_KEEP` | `&STRONGOPTS nvmodes_keep` | `&STRONGOPTS nvmodes_keep` | GSI 8; JEDI original FIX namelist |

Set these in experiment configuration/environment *before* sourcing the generated `config.base` to override the existing values. Leaving them unset preserves the original values. Existing `ANALYSIS_JCAP`, `ANALYSIS_JCAP_B`, and `NMEM_ENS` synchronization is unchanged.

The JEDI synchronizer modifies only the staged `$DATA/berror/gfs_gsi_global.nml`, not FIX. It requires exactly one matching key in each target namelist group and fails on ambiguity. The GSI script consumes the same settings in its generated namelist.

## Scientific differences deliberately not unified

- GSI `anavinfo` variable tables versus JEDI's GSIBEC state/control vectors, including field naming, trace gases, hydrometeors, and tracer definitions.
- GSI/JEDI input observations and QC pathways; BUFR and IODA NetCDF are not interchangeable.
- GSI and JEDI background and ensemble staging, including Gaussian-grid versus cubed-sphere representations.
- GSI 4DEnVar logic can prepend `tlnmc_option=3` in `STRONGOPTS`; this existing override is not changed. Confirm the effective setting before claiming scientific equivalence.
- GSI `&HYBRID_ENSEMBLE` localization defaults (e.g. horizontal scales) versus GSIBEC's existing FIX configuration; these are not assumed equivalent.
- The `correlated_observations` entries in `global_anavinfo.l127.txt` are not moved: no matching JEDI configuration semantics have been established.

## Validation

Run `bash -n dev/scripts/exglobal_atmos_anal.sh` and `python -m py_compile ush/python/pygfs/task/{gsibec_config,atm_analysis}.py`. A full regression requires rendering GSI `gsiparm.anl`, inspecting the staged JEDI GSIBEC namelist, and running both analysis tasks on Ursa. No Rocoto XML, upstream task dependencies, or staging logic was modified.
