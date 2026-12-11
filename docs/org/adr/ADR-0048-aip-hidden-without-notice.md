# ADR-0048: AIP-vänlig hidden without a notice to users who had it ticked

Date: 2026-12-11 · Ticket: BUT-2576 · Status: accepted (default taken, told to Malin)

## Context

Malin chose to hide the diet badge "AIP-vänlig" until the ingredient registry can tell grains,
legumes, seeds, sugar, cocoa and coffee apart. Hiding it also stops it working as a tracked
diet for anyone who had ticked it.

## Conflict

Product Manager: a user who ticked AIP loses the filter silently; show a one-time notice.
Data/ML, Architect: hide the key everywhere a user sees or tracks it; no stance on a notice.

## Decision

No notice. AIP is a diet, not an allergy; a notice is new UI for a case the closed test group
may not have; Malin's quality principle weighs against extra UI. Decided by the priority order
(trust > velocity) only in that a silent wrong "passar" is removed; the notice is put to Malin
in the result reply, and she can ask for it.
