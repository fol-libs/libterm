# Summary

[Introduction](intro.md)

# Getting Started

- [Installation & Dependencies](getting-started/installation.md)
- [Quickstart](getting-started/quickstart.md)

# Architecture

- [3-Tier Architecture & Module Graph](architecture/overview.md)

# Core Modules

- [VT Engine & Screen Grid (`vt`, `osc`, `kitty`)](modules/vt-and-grid.md)
- [Input Encoders, Gestures & `/proc` (`input`, `proc`)](modules/input-and-proc.md)
- [PTY Session Manager (`session`)](modules/session.md)
- [Fonts, Shaping, COLRv1, Slug & Sprites (`pfont`, `font`, `colrv1`, `slug`, `sprites`)](modules/fonts-and-glyphs.md)
- [Embedded GLES3, DMA-BUF & CPU Rendering (`gpu`, `render`, `media`)](modules/gpu-and-render.md)

# Specifications & Embedding

- [Standard VT, CSI, DCS, OSC & Graphics Spec](specs/vt-and-osc-spec.md)
- [OSC 44xxx Extended Protocol Specification](specs/osc44xxx-spec.md)
- [Host Embedding Guide (`surf` & `term`)](specs/embedding-guide.md)

# Tooling & Reference

- [Diagnostic CLI (`libterm`)](cli.md)
- [Complete API & Module Index](reference/api-index.md)
- [Testing, Verification & Acknowledgments](reference/testing-and-acknowledgments.md)
