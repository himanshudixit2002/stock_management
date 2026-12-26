# Chiku, the guide who shows the way

26 December 2026, in the app since 1.0.47.

Chiku is a small squirrel and the only guide of the app. Somebody taps him and says what
happened: "naya maal aaya hai". He says what he understood, goes to that page, shows a short
moving picture of how it works, and then does it together with them, one button at a time.

He took the place of everything that explained the app before: Nova's hints on Home, "Get your
shop going", "New for you", the tip of the day, setup questions that opened by themselves, and
the long list on the help page. What each of them offered he can do too, and a test holds that.

## Rules that must stay true

1. He comes when he is called. The only thing he ever does by himself is one hello, once.
2. He never taps, writes or saves. He only opens pages.
3. He says what he understood before he walks. "No, something else" is always there.
4. He does not know? He says so. He is not sure? He shows up to three to choose from.
5. He never covers the words he points at.
6. "Stop" is always there, and the phone's back key.
7. He shows nobody what they may not see (`FeatureVisibility`). What is switched off he names,
   and only the owner is shown the switch.
8. The word he says is the word on the button.
9. No points, no streaks, no messages, no red dots, and never sad because somebody was away.
10. What people want is understood on the phone: no AI, no cost, no internet. Only speaking uses
    the phone's own hearing, as everywhere in the app, and that may need internet.

## Where things are

| Part | Where | What it does |
|---|---|---|
| Himself | `lib/widgets/chiku/` | The drawing, 34 moves, his round door, being touched |
| Eyes | `lib/guide/eyes.dart` | Finds a button by the words on it, brings it into view |
| Book | `lib/guide/guide_book.dart` | A topic for every page, every setting, the jobs that share a page, and questions that words answer |
| Ears | `lib/guide/understanding.dart` | Which topic a sentence means |
| What people say | `lib/guide/phrases.dart`, `more_phrases.dart` | About 3,200 sentences with their topics, and words that mean the same |
| Jobs | `lib/guide/guides.dart` | 22 jobs, step by step on the real page |
| Runner | `lib/guide/guide_runner.dart` | What comes next, from what is on the screen |
| Layer | `lib/widgets/guide/guide_layer.dart` | Him over the app: the ring, his words, where he sits |
| Sheet | `lib/widgets/guide/ask_chiku.dart` | "What happened?" |
| Picture | `lib/widgets/guide/how_it_works.dart`, `job_plays.dart` | The moving pictures: 17 with him in them, and those of the setup talk |
| Hello | `lib/widgets/guide/chiku_hello.dart` | The one hello |

His door is in the head of every page (`GuideFace`), and on a computer "Show me how" in the
menu. Not on camera pages, signing in, the setup talk and the platform console.

## How to teach him more

**A new page** he knows by himself: he says what it is for and how to get there. A test asks for
its Hinglish sentence in `guide_words.dart`.

**A new job** is a list of steps in `guides.dart`: what to look for, and one sentence in both
languages. Where a part has no words of its own it gets a key from `guide_parts.dart`. How he
knows that it is done: something on the page (`done`), or what the app itself says (`told`,
heard through `lib/utils/app_news.dart`). `changes` says which way the number of a product goes
in it. Without that he does not tell "28 is now 48": in a shop with two counters somebody else
may have sold it.

**A page with several jobs** has one topic for each: "Who owes" is the page, and "Take money",
"Ask for the money" and "Pay a supplier" are jobs on it (`_jobs` in `guide_book.dart`). One guide
for the whole page is wrong for everybody who came for the other job: "remove a helper" ended at
"Give a key".

**Its test** is a newcomer (`test/guide/jobs/newcomer.dart`): somebody who does what Chiku says
and nothing else, on the real page with a pretend shop, on a phone and on a computer. When a
button gets another name, that test turns red. Try it with an **empty** shop as well: there the
pages ask other things, like the price of something new.

**Somebody was misunderstood?** Add their sentence to `more_phrases.dart`. Words that stand in
half of all sentences ("dukaan", "list", "diya") must not be in a group of `ideas`: they would
pull everything to one page. Small words that turn a sentence round ("Raju **ne** diya", "Raju
**ko** diya") are in `_between` in `understanding.dart`.

**A new move** is a few new numbers. He is not a film and not a picture file: `chiku_pose.dart`
has the numbers that make him, springs pull each of them to its new place, and so nothing jumps
and any move can be broken off. `Chiku.go` answers **false when he was called away**; whoever
waits for him must then stop.

## How he behaves

- He sits on the upper edge of the thing he points at. When that is too high up, he stands
  beside it. His words stay near and leave free what is needed next.
- He answers in the language he is asked in, and that stays until somebody asks in the other.
  Hinglish is polite everywhere: "kijiye", never "karo".
- He knows the names in the shop: "Cafe Aroma ne paisa diya" is a customer who pays. The names
  are on the phone already and stay there.
- He goes without asking only when he is sure: 1.4 times ahead of the second page, and he knows
  at least two words and half of the sentence.
- He scrolls on only when the person has rested for two seconds.
- While a page is being fetched he waits, up to fifteen seconds. On an empty page ("You owe
  nobody") he says that there is nothing to do.
- When another page opens meanwhile he does not follow it. When a sheet opens that is not of the
  job he goes to his door, and is back when it is closed.
- At the counter, at the camera and in the setup talk he shows the picture first and only opens
  the page.
- A field that was filled before he came does not count as done: it may be the old number.
- With "less movement" set on the phone he does not run. He is simply there.
- He can be stroked, tickled and given a peanut on his own sheet. On the pages of the shop the
  finger goes through him to the button below.

## How well he understands

"New" are 100 sentences from somebody who had never seen the app, short and badly typed as in a
chat, and kept back until everything was done. The app has a page for 88 of them. He was measured
on them once, before he was taught two of them:

| | First day, 100 old ones | Now, the same | Now, 100 new ones |
|---|---|---|---|
| The app has a page for | 83 | 88 | 88 |
| The first answer is right | 49 | 65 | 65 |
| It is among his three | 68 | 78 | 78 |
| He goes there without asking | | 27 times, once wrongly | 46 times, twice wrongly |

They are imagined sentences. Real people will tell. **Not tried yet:** a real phone and how fast
he is on a cheap one, the microphone, real people from shops, and somebody who speaks Hindi every
day reading his sentences.

## Decided while building

| What | Why | If it is wrong |
|---|---|---|
| He is always there, without a switch | He covers nothing and is the only help there is | One switch to add |
| An empty Home has no button "Add products" | Only the hello was wished for. It is his first choice | One more tap on the first day |
| Nobody touched the hello for 40 seconds: he goes in, and says it another time | It should be seen once by a person | Somebody sees it twice |
| "Tap me here, any time." stands at his door for 6 seconds after it | So that he is found again | A word too many |
| The new names of the pages are a choice in his sheet, for 60 days, in shops from before 26 December | It was a guide of its own before | One place less for another choice |
| A word he has never heard counts as "customer", "supplier" or "item" when it is in a name of the shop | Real sentences are full of names | He shows three cards, or goes to the wrong one of two pages |
| Hello, how are you and thank you get an answer | He is a friend | Three answers too many |
| Every job has its moving picture first | People should see how it works | One more tap for somebody in a hurry |
| Steps only some shops need are not counted in "2 of 4" | The job would look longer than it is | A number that does not fit |
| "Who owes" itself has no steps, only the jobs on it have | One page, three wishes | One more word from the person |

## Ways that were looked at

| Way | Good | Bad | |
|---|---|---|---|
| He points at the real buttons, found by their words, with a drawn picture first | Exact, free, works offline, always the newest page | Each full job has to be written once | **This one** |
| AI looks at a picture of the screen at each step | Nothing to write | Costs money at each step, slower, may point at the wrong place, and sends the shop's screen away | No |
| Films of each function | Easy to watch | Old after every change of a page, big to load, one for each language | No |
| A bought guide service | Ready made | A monthly bill, their look, their server sees the shop | No |

Pointing at the real button beat a paper guide: 26% faster, fewer mistakes, less help
([Stencils, 2005](https://profiles.wustl.edu/en/publications/stencils-based-tutorials-design-and-evaluation/),
read in short only). A short film of the whole job before the steps helped first-time users in
Bangalore a lot ([Microsoft Research India](https://www.microsoft.com/en-us/research/publication/full-context-videos-for-first-time-non-literate-pc-users/),
35 people). Help that comes when it is asked for is better than a tour at the start
([Nielsen Norman Group](https://www.nngroup.com/articles/onboarding-tutorials/)). The first two
studies are old or small. They point a way, no more.

## Not built

- Speaking aloud. He can be spoken to. If he is to speak one day: with the one voice of the app
  (`NovaSpeaker`), never with a player of his own.
- Two wishes in one sentence, one after the other. He offers both.
- "Show me" in Nova's answers, and "Or just tell Nova" at the end of a job.
- Steps for "They took it", when the van of a supplier is there.
- He is drawn at full speed also while he waits at a step. That costs a little battery.
