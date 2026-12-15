// Die Beispielinhalte auf Englisch. Aufbau und Kennungen wie in data.ts, sonst fände der Ablauf die Stapel nicht.
import { card, type Deck } from './data';

export const decks: Deck[] = [
  {
    id: 'mikro', name: 'Microeconomics', exam: ['Exam in 12 days', '3 new cards a day, about 2 minutes'],
    files: [['Lecture 3 Elasticity', 'pdf', '42 pages'], ['Lecture 4 Monopoly', 'pdf', '38 pages']],
    cards: [
      card('m1', 'due', 'What does price elasticity of demand measure?', 'By how many percent quantity changes when the price rises by one percent',
        ['What does price elasticity measure?', 'Percent change in quantity for a one percent higher price'], 'Question and answer now work without a subordinate clause.',
        'Elastic like a rubber band: when the price pulls, quantity gives.', 'If coffee costs 1% more and people buy 0.5% less, the elasticity is −0.5.', 'Lecture 3 Elasticity, page 4'),
      card('m2', 'new', 'Which goods tend to have inelastic demand and what is usually the reason for it?', 'Goods that are hard to give up even when prices rise, because there are few or no alternatives, for example salt, medicine or petrol',
        ['When is demand inelastic?', 'When alternatives are missing, as with salt or medicine'], 'Your card asked two things at once. Now it is one question, with the examples from your lecture.',
        'Nothing replaces the salt in your soup, whatever it costs.', 'If the price of salt rises, you still buy the same amount. Quantity barely reacts.', 'Lecture 3 Elasticity, page 11'),
      card('m3', 'new', 'Where does a monopolist maximize profit?', 'Marginal revenue = marginal cost',
        ['Profit maximum in a monopoly?', 'Marginal revenue = marginal cost'], 'The question is shorter now. The answer was already to the point.',
        'Think MR = MC: Mister Monopoly counts.', 'As long as one more unit brings in more than it costs, it pays off. After that it doesn’t.', 'Lecture 4 Monopoly, page 7'),
      card('m4', 'learn', 'What is consumer surplus?', 'Willingness to pay minus price',
        ['Consumer surplus?', 'Willingness to pay minus price'], 'Two words are enough for the question.',
        'The surplus is what stays in your wallet.', 'You would pay €5 and it costs €3. Your surplus is €2.', 'Lecture 3 Elasticity, page 23'),
      card('m5', 'new', 'What does the law of demand say?', 'When the price rises, the quantity demanded falls',
        ['Law of demand?', 'Higher price, lower quantity'], 'Four words say the same thing.',
        'Price up, quantity down, like a seesaw.', 'When pizza gets more expensive, some people have pasta more often.', 'Lecture 3 Elasticity, page 2'),
    ],
    more: [['What is cross-price elasticity?', 'How quantity reacts to the price of another good'], ['What is a Giffen good?', 'A good people buy more of when its price rises'], ['What does the Lerner index show?', 'The markup of price over marginal cost']],
    gap: 'cross-price elasticity, Giffen goods and the Lerner index',
  },
  {
    id: 'statistik', name: 'Statistics',
    files: [['Notes chapter 5 Testing', 'pdf', '26 pages'], ['Formula sheet', 'md', '4 sections']],
    cards: [
      card('s1', 'due', 'What is a type I error?', 'Rejecting a true null hypothesis',
        ['Type I error?', 'H₀ is true but gets rejected'], 'With H₀ the answer is quicker to read.',
        'Alarm comes first: type I is the false alarm.', 'The smoke detector goes off, but nothing is burning.', 'Notes chapter 5 Testing, page 3'),
      card('s2', 'due', 'What does the p-value tell you?', 'How likely a result at least this extreme would be if the null hypothesis is true',
        ['What does the p-value say?', 'Probability of data this extreme if H₀ is true'], 'The condition now sits briefly at the end.',
        'p for pure luck: how much chance would this data need?', 'p = 0.03 means: if H₀ holds, you see this in only 3 out of 100 cases.', 'Notes chapter 5 Testing, page 9'),
      card('s3', 'new', 'What is the median?', 'The value in the middle of the sorted data',
        ['Median?', 'Middle value of the sorted data'], 'Same content, fewer words.',
        'The median sits in the middle, like the median strip on a road.', 'For 1, 2, 9 the median is 2 and the mean is 4.', 'Formula sheet, section 1'),
    ],
    more: [['What is a type II error?', 'Keeping a false null hypothesis'], ['What is the power of a test?', 'The probability of finding a real effect'], ['When do you use a t-test?', 'For means, when the variance is unknown']],
    gap: 'the type II error, power and the t-test',
  },
  {
    id: 'recht', name: 'Contract law',
    files: [['Contract law notes', 'pdf', '64 pages']],
    cards: [
      card('r1', 'learn', 'What does a contract need to be formed?', 'An offer, acceptance, consideration and the intention to be bound',
        ['What forms a contract?', 'Offer, acceptance, consideration, intention'], 'The four parts now stand side by side.',
        'Offer, accept, pay, mean it.', 'You offer a bike for £50, a friend says yes and both of you mean it. That is a contract.', 'Contract law notes, page 5'),
      card('r2', 'due', 'What happens to an offer after a counter-offer?', 'The original offer ends and can no longer be accepted',
        ['Effect of a counter-offer?', 'It ends the original offer'], 'Only the effect is left, and that is what the exam asks.',
        'New price on the table, old one off it.', 'You offer £900 for a £1,000 car. If that is refused, you cannot simply go back and accept the £1,000.', 'Contract law notes, page 31'),
    ],
    more: [['Is an advert usually an offer?', 'No, it is an invitation to treat'], ['When does a posted acceptance count?', 'As soon as it is posted']],
    gap: 'the invitation to treat and the postal rule',
  },
  {
    id: 'spanisch', name: 'Spanish B1',
    files: [['Lesson 6 Past tenses', 'pdf', '12 pages']],
    cards: [
      card('e1', 'due', 'to remember', 'acordarse de', ['to remember (someone)', 'acordarse de'], 'With “someone” in the question, the “de” sticks too.',
        'Acordarse sounds like a chord: it is still in your ear.', 'Me acuerdo de ti means: I remember you.', 'Lesson 6 Past tenses, page 2'),
      card('e2', 'new', 'yesterday I ate', 'ayer comí', ['I ate (yesterday)', 'comí'], 'Now the card only asks for the form.',
        'Eaten yesterday, stress at the end: co-MÍ.', 'Ayer calls for the preterite, because the action is finished.', 'Lesson 6 Past tenses, page 5'),
      card('e3', 'due', 'nevertheless', 'sin embargo', ['nevertheless', 'sin embargo'], 'It can’t get any shorter. I left nothing out.',
        'Without an embargo, things go on nevertheless.', 'Llueve. Sin embargo, salgo means: It’s raining. Nevertheless, I’m going out.', 'Lesson 6 Past tenses, page 9'),
    ],
    more: [['two years ago', 'hace dos años'], ['suddenly', 'de repente'], ['I used to play', 'antes jugaba']],
    gap: 'hace with time spans, de repente and the imperfect',
  },
];

export const imported: Deck = {
  id: 'anki', name: 'Capitals', files: [['World atlas excerpt', 'pdf', '8 pages']],
  cards: [
    card('h1', 'due', 'Portugal', 'Lisbon', ['Capital of Portugal?', 'Lisbon'], 'Now the whole question is there.', 'Lisbon lies on the Tagus, where the trams squeal.', 'Lisbon is on the Atlantic coast.', 'World atlas excerpt, page 3'),
    card('h2', 'due', 'Australia', 'Canberra', ['Capital of Australia?', 'Canberra'], 'Now the whole question is there.', 'Not Sydney: Can-berra can do it better.', 'Canberra was built as a compromise between Sydney and Melbourne.', 'World atlas excerpt, page 7'),
    card('h3', 'learn', 'Canada', 'Ottawa', ['Capital of Canada?', 'Ottawa'], 'Now the whole question is there.', 'O for Ottawa, O for “oh, not Toronto”.', 'Ottawa lies on the border of Ontario and Quebec.', 'World atlas excerpt, page 5'),
  ],
  more: [['New Zealand', 'Wellington'], ['Morocco', 'Rabat'], ['Norway', 'Oslo']], gap: 'New Zealand, Morocco and Norway',
};
