# Development Platform Lead — Assessment Response

**Theme: move the team from a reactive queue to a product with a roadmap, defined offerings and adoption targets.**

## What the first month told me

Three engineers support ~150 developers (1:50). Every complaint is the same root cause from a different angle: the team absorbs demand reactively rather than shipping a product. Variability multiplies support cost ("everyone works differently"); bespoke support for bespoke teams earns "they don't understand our product"; a queue with no roadmap produces "no time for ideas"; shipping without designing adoption produces "some teams still use the old approach." At 1:50 coverage the only sustainable model is self-service, standard golden paths, automation and AI leverage — not more effort. **So I change how the team works before adding to what it works on.**

## Approach, and why

**1. Convert the queue into a product (weeks 1–4).** Single intake for all platform demand; a standing forum with development leads and a Principal Engineer as representative customers; a published catalogue of what the team owns and does not own; a quarterly roadmap that dev leaders help rank. *Why:* "they don't understand our requirements" is fixed by continuous customer discovery, and "no time to implement" is a capacity-allocation problem — solved by explicit allocation (~50% roadmap / 30% committed demand / 20% toil reduction), not extra effort. A rotating "runner" absorbs interruptions so the others keep shipping.

**2. Treat recurring support as product defects.** Rank the top ten recurring request types by hours consumed; fund a fix for each with an owner and a target that "this class of request no longer reaches us" via self-service runbook, pipeline guardrail or automated remediation. *Why:* removing the largest toil sources buys back the capacity that funds everything else.

**3. Golden paths instead of bespoke infrastructure.** Ship opinionated self-service assets: Terraform/Bicep modules for standard dev/test topologies, an AKS application baseline, reusable pipeline templates (Azure DevOps, GitHub Actions where it fits), environment templates, OpenTelemetry/Prometheus/Grafana observability by default, policy-as-code guardrails. One supported path per common archetype plus a real exception route. *Why:* three engineers cannot hold 150 developers' unique choices; the answer to variability is not a mandate but making the standard path the fastest and cheapest option.

**4. Make adoption the deliverable.** Each improvement ships with a named product-team co-owner, funded migration work (we migrate *with* teams, not at them), a champion per team, and a sunset date for the superseded approach. Segment teams: go deep with high-traction teams; co-design an archetype with teams whose products genuinely have unusual requirements; stop subsidising laggards rather than forcing them. *Why:* previous improvements stalled because shipping counted as done. Adoption needs an owner, a budget and a deadline — and I will not run big-bang migrations that risk release commitments.

**5. Multiply the team with AI, and contain the risk it adds.** Use Copilot/agents to generate IaC and pipeline boilerplate from golden-path templates, summarise build and deployment failures, and draft answers to common requests from our documentation. Because this raises change volume, pair it with automated guardrails — policy-as-code, required review, pipeline security and compliance gates. *Why:* this is the realistic way a three-person team closes a service gap without headcount, provided safety checks are automated rather than manual.

**6. Prove value in numbers.** Report DORA metrics plus toil hours per team, lead time to obtain an environment, golden-path adoption rate and cost per non-prod environment; run a cost pass (rightsizing, non-prod scheduling, licence/SKU rationalisation) with recommendations to you. *Why:* "more value from tooling" is answered with evidence, and a baseline is how I show progress below.

| 90-day commitment | Measure |
| --- | --- |
| Roadmap, catalogue and intake live; allocation in effect | Queue ceiling held; runner rotation working |
| Top 5 recurring support causes removed or self-served | Their support hours trending to near zero |
| One golden path used end-to-end by two pilot teams | Environment lead time and change-failure rate for pilots |
| Two more improvements in migration with co-owners and sunset dates | Teams live; old approach disabled for early cohorts |

## Leading the team through it

Keep priorities few and visible; protect roadmap engineers from ad-hoc demand; use one-on-ones to widen skills (cloud/IaC, pipelines, observability, security) so no capability sits with one person; require runbooks over heroics. I will report progress, missed commitments and revised dates plainly — a roadmap I can defend beats an ambitious one I cannot.

## Assumptions

Three FTE is fixed for now, so the plan relies on leverage not hiring; Azure primary with AWS retained, Azure DevOps as main pipeline platform; no authority to mandate tooling on teams that don't report to me, so service quality, influence and sunset dates are my levers; budget approval and release coordination/approval sit outside me; legacy products with immovable stacks need long-lived supported patterns rather than migration; and you back the allocation and sunset decisions publicly.
