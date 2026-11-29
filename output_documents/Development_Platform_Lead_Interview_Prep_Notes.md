# Interview Preparation Notes — Development Platform Lead

Companion to `Development_Platform_Lead_Assessment_Response.md` (the one-page submission). These notes are **not** part of the submission — they are the reasoning behind it and material for the follow-up conversation.

## Why the submission is structured this way

| Signal in the brief | Root cause I claimed | Move that answers it |
| --- | --- | --- |
| "Too much time helping teams with the same problems" | Reactive queue, no self-service, toil is invisible and unmanaged | Move 2 (toil as defects), Move 1 (runner rotation, allocation) |
| "Every team works differently" | No golden path; platform supports bespoke choices | Move 3 (opinionated paths + exception route) |
| "Platform team doesn't understand our requirements" | No product discovery loop | Move 1 (customer forum, published catalogue) |
| "Improvements introduced, some teams still on the old approach" | Adoption never owned, funded or dated | Move 4 (co-owner, funded migration, sunset date) |
| "Plenty of ideas, never time" | No capacity allocation, no roadmap | Move 1 (explicit 50/30/20 split) |
| "More value from tooling investment" | No metrics, no cost/usage evidence | Move 6 (DORA + toil + FinOps reporting) |

Deliberate choices:
- **Led with a diagnosis, not a plan.** The brief is a set of symptoms; demonstrating that all six share one cause shows systems thinking, which is the actual level being tested.
- **Named the 1:50 ratio.** It justifies every "leverage not effort" decision and pre-empts "why not just hire more people".
- **Included things I will *not* do** (no mandates, no big-bang migrations, no forcing laggards). Leaders are assessed on restraint as much as ambition, and it respects the PD boundary that release coordination/approval stays with Delivery.
- **Committed to reporting bad news plainly.** The manager's real question is whether they can trust estimates from someone who does not report to the delivery line.
- **Assumptions are load-bearing**, not decorative: fixed team size, no authority over non-reporting teams, and manager backing for sunset decisions. If any is wrong the plan changes, and saying so demonstrates judgement.

## Likely follow-up questions and my answers

**"Which of the six complaints do you fix first, and what do you drop?"**
Sequencing: capacity relief first (runner rotation + queue ceiling) because nothing else lands while the team is interrupt-driven; then the top toil sources; the golden path lands only after two pilot teams co-design it. I would explicitly *not* start a tool migration or a standards mandate in quarter one.

**"How do you handle a team that refuses to move?"**
Diagnose why first — usually the path does not fit their constraints, or a previous migration burned them. Then: fix the path if it genuinely does not fit, keep supporting them on the legacy pattern with a documented cost, and stop offering them bespoke convenience (new environments and new tool licences are provisioned through the standard path). Escalation to their development manager is a last resort and never the first move, because I have no authority over them.

**"150 developers, three of you — is 50% roadmap realistic?"**
It is the target, not day one. Realistically I would start at roughly 30/50/20, publish the ratio honestly, and move it as toil falls. If it cannot move over two quarters, that is the evidence for a business case for more staff or a reduced support scope — which is a conversation I would bring with numbers, not frustration.

**"How do you actually use AI agents in this platform, concretely?"**
Highest-value, lowest-risk first: scaffolding Terraform/Bicep and pipeline YAML from golden-path templates; summarising failed builds and deploy logs; drafting responses to repeated support questions; test generation for the platform's own code; agent-generated IaC review comments. Lower trust for now: autonomous apply/plan merges, production changes, security-sensitive policy edits. Guardrails: agents operate on branches with required review, policy-as-code pre-merge checks, no standing write access to production, and I measure change-failure rate on AI-assisted changes the same as any other.

**"What if the AI tooling investment is the thing leadership wants value from?"**
Then we measure it: Copilot/agent licence cost per active developer against acceptance rate, cycle-time and support-load trends for teams using it. If it is not showing up, I would say so and reallocate rather than defend a purchase.

**"Azure versus AWS — how do you handle both?"**
Azure primary for new work, keep AWS capability alive and document the specific reason any workload stays there; identify the one or two AWS workloads with the clearest business case to migrate and do one of them properly rather than publishing a migration plan nobody funds. Abstraction only at the interface level (pipeline templates, module contracts), not a lowest-common-denominator multi-cloud layer.

**"How do you manage staff across Melbourne and Manila?"**
Same expectations, same one-on-one cadence, deliberately overlapping hours for handover, decisions documented rather than decided in Melbourne corridors, and at least one on-call rotation owned by each location so no site becomes second-tier support.

**"What breaks this plan?"**
Three things: the team's committed delivery load growing (I renegotiate scope rather than silently absorbing it); no manager backing on sunset dates (adoption then reverts to volunteering, which has already failed once); and piloting the golden path with a team that has no appetite for it. Mitigation for the last one: pick the pilot teams for willingness, not for how representative they are.

## Personal metrics I would bring to the six-month review

- Support hours per week per engineer, and share spent on the top recurring request types.
- Lead time from "developer needs an environment" to "environment available".
- Percentage of active services on a golden path.
- DORA four, split by teams on the path versus teams off it — this is the number that ends the variability debate.
- Non-prod cloud spend per environment and total, plus licence utilisation for the tooling leadership asked about.
