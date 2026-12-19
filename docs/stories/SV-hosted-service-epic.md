# SV: ADE Computer as a hosted monthly service (epic)

Status: **Draft, waiting for the owner's yes.** Asked for on 2026-12-17: "I want to be able to provide this as a service
for a monthly fee". On the picker the same day, the owner chose **A**: we host each computer on Fly, and the customer
signs in with their own Claude plan inside it.

Risk: **high** for every code story. They involve money, sign-in, customer data and production. Each code story gets
the thorough review plus one adversarial pass on the stronger model, with at most one fix round.
Verification: `bash tests/run.sh`.

Line numbers are from origin/main at b185db3.

## What the customer gets
1. They pick a region on the website, pay monthly, and get an email with a link to their computer.
2. The link opens their desktop in any browser. It asks for the desktop password the first time.
3. Inside, they sign in to Claude with their own plan or key. We never pay for or resell model use.
4. The computer stops when nobody uses it, and opening the link starts it again.
5. If they cancel, the computer stops at the end of the period they paid for. It and its home are deleted 7 days later.
   They can download their home before then.

## The first plan (coordinator defaults; the owner sets the real numbers)
| | |
|---|---|
| Price | $29 a month |
| Computer | One: 2 shared CPUs, 4 GB of memory, 10 GB home (PC4's defaults) |
| Hours | 200 running hours a month included. At the limit it stops and the customer is told |
| Regions | iad, ams or sin, chosen at sign-up |
| Our Fly cost | About $7 to $9 for 200 hours, plus $1.50 for the home (`lib/fly-prices.txt`, 2026-11-22) |
| Worst case | A computer running all month: about $27 to $34. The hour limit prevents it |

## Stories, in build order
| Story | What | Who | Depends on |
|---|---|---|---|
| SV0 | A Fly organisation for ADE with your card on it. PC4's owner check passes there | owner | |
| SV1 | Decision record: where the service runs, how it holds its Fly token, what it stores, and when a computer counts as idle | architect | SV0 |
| SV2 | The computer's public https link with a key (the PC11 draft) | build | SV1 |
| SV3 | Stops when idle, starts when the link is opened | build | SV2 |
| SV4 | The service: a payment makes a computer; a cancel stops it and later deletes it; the hour limit | build | SV1, SV2 |
| SV5 | The customer's page: sign in with an emailed link; see the desktop link, hours used and status; start, stop and manage billing | build | SV4 |
| SV6 | Website: a pricing page with a sign-up button, plus terms and privacy pages | build + owner | SV4 |
| SV7 | Running it: an alert when a computer or the service fails, and a daily check of Fly's bill against payments | build | SV4 |

SV2 to SV5 go live together. None of them is switched on for customers before SV7 and the owner's checklist below.

## Decisions this changes
- **A public address.** PC4 gives a computer none (`README.md:317-318`, "No public address"). SV2 gives it one on Fly's
  own https address, opened only with a 256-bit key in the link and then the desktop password. This reverses a PC4
  decision, so SV1 records it.
- **A token we hold.** Today the launcher never sees a Fly token (`README.md:292-293`). The service needs one to make
  customers' computers. It is a token scoped to the ADE organisation, created by the owner, stored only as a Fly secret
  of the service, and never shown in chat, logs or code.
- **Snapshots on.** PC4 turns Fly's daily volume snapshots off (`lib/ade-computer-fly.sh:326`,
  `--scheduled-snapshots=false`). A paid customer's home keeps them on.

## Questions SV1 must settle
- **What counts as idle.** Fly stops a Machine when no connection is open. But an agent can be working with nobody
  watching, and stopping then would kill its work. Default: stop after 30 minutes with no desktop connection **and**
  no agent at work.
- **Where the service lives.** Default: a new private repo in better-ade, running as one small Fly app in the ADE
  organisation.
- **What we store about a customer.** Default: email, region, plan, computer name and status. No card data: the
  payment provider holds it.

## The owner decides or does (no code)
- **Payment provider.** Default: a merchant of record such as Paddle or Lemon Squeezy, which charges and pays sales
  tax and VAT for us. Stripe instead only if your business is in a country Stripe supports and you will file taxes
  yourself.
- A business that can take payments, and an account with the payment provider.
- Terms of service and a privacy policy, read by a lawyer. We draft the pages; we do not write the legal text as final.
- A check that Anthropic's terms allow customers to sign in to Claude on computers we host for them.
- A support email address.
- The price, the hour limit and the regions.

## Rules every story keeps
- **Customers' computers stay apart.** Each computer is its own Fly app on its own private network (PC4,
  `lib/ade-computer-fly.sh:322`). One customer's computer can never reach another's.
- **No secret leaves its place.** Desktop passwords, link keys and the Fly token never reach chat, logs, email or the
  repo. The email carries the link; the page shows the password once.
- **Money moves only on the provider's own events.** A computer is made, stopped or deleted only on an event from the
  payment provider whose signature is checked, or by the customer on their own page.
- **Deleting is slow and logged.** A computer and its home are deleted 7 days after a cancel, never sooner, and each
  deletion is recorded.
- **Tests use fakes.** The tests use a fake `fly`, a fake payment provider and fake email. CI never gets a real token.
