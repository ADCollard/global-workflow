"""Update selected keys in a staged Fortran GSIBEC namelist (never the FIX original)."""
import os
from pathlib import Path
import re
import tempfile


def synchronize_gsibec_namelist(path, jcap=None, jcap_b=None, nmem=None,
                                 beta_s0=None, tlnmc_option=None, nvmodes_keep=None):
    path = Path(path)
    original = path.read_text()
    replacements = {'GRIDOPTS': {'jcap': jcap, 'jcap_b': jcap_b},
                    'HYBRID_ENSEMBLE': {'n_ens': nmem, 'beta_s0': beta_s0},
                    'STRONGOPTS': {'tlnmc_option': tlnmc_option,
                                   'nvmodes_keep': nvmodes_keep}}
    updated = original
    for section, keys in replacements.items():
        values = {k: v for k, v in keys.items() if v is not None and str(v).strip()}
        if not values:
            continue
        for key, value in values.items():
            if key == 'beta_s0':
                try:
                    number = float(value)
                except (ValueError, TypeError) as exc:
                    raise ValueError(f'{section}.{key}: invalid float {value!r}') from exc
                if not (0.0 <= number <= 1.0):
                    raise ValueError(f'{section}.{key}: expected value between 0 and 1')
                values[key] = number
                continue
            try:
                number = int(value)
            except (ValueError, TypeError) as exc:
                raise ValueError(f'{section}.{key}: invalid integer {value!r}') from exc
            if number < 1 or str(value).strip() != str(number):
                raise ValueError(f'{section}.{key}: invalid positive integer {value!r}')
            values[key] = number
        block_re = re.compile(r'(?im)^\s*&'+re.escape(section)+r'\b[^\n]*\n.*?^\s*/\s*(?:!.*)?$', re.S | re.M)
        blocks = list(block_re.finditer(updated))
        if len(blocks)!=1:
            raise ValueError(f'{path}: expected one &{section} block, found {len(blocks)}')
        block=blocks[0].group(0)
        for key, number in values.items():
            # Preserve formatting and comments, fail on missing or duplicate entries.
            field_re = re.compile(r'(?im)(\b'+re.escape(key)+r'\s*=\s*)([^,\n!/]*)')
            matches = [m for m in field_re.finditer(block) if not block[:m.start()].split('\n')[-1].lstrip().startswith('!')]
            if len(matches)!=1:
                raise ValueError(f'{path}: expected one {section}.{key}, found {len(matches)}')
            m=matches[0]
            block=block[:m.start(2)]+str(number)+block[m.end(2):]
        updated=updated[:blocks[0].start()]+block+updated[blocks[0].end():]
    if updated == original:
        return
    fd, temp = tempfile.mkstemp(prefix='.gsibec-', dir=path.parent)
    try:
        with os.fdopen(fd,'w') as out:
            out.write(updated)
        os.chmod(temp, path.stat().st_mode)
        os.replace(temp,path)
    finally:
        if os.path.exists(temp): os.unlink(temp)

