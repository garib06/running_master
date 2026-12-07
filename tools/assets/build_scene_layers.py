"""Compatibility shim: delegates scene asset builds to tools/assets/build_all.py."""

from build_all import main


if __name__ == '__main__':
    main()
