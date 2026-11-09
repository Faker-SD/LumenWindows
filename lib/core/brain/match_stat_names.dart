// Which team stats each sport shows after a game begins, in this order, and
// what they are called. A key is ESPN's stat name. `a|b` takes the first of the
// two the reply has; `a+b` shows them as one, such as 1/4 power plays.

const statNames = {
  'Soccer': {
    'possessionPct': 'Possession',
    'totalShots': 'Shots',
    'shotsOnTarget': 'Shots on target',
    'wonCorners': 'Corners',
    'foulsCommitted': 'Fouls',
    'yellowCards': 'Yellow cards',
    'redCards': 'Red cards',
    'offsides': 'Offsides',
    'saves': 'Saves',
    'totalPasses': 'Passes',
  },
  'Basketball': {
    'fieldGoalsMade-fieldGoalsAttempted': 'Field goals',
    'fieldGoalPct': 'Field goal %',
    'threePointFieldGoalsMade-threePointFieldGoalsAttempted': 'Three pointers',
    'threePointFieldGoalPct': 'Three point %',
    'freeThrowsMade-freeThrowsAttempted': 'Free throws',
    'freeThrowPct': 'Free throw %',
    'totalRebounds': 'Rebounds',
    'offensiveRebounds': 'Offensive rebounds',
    'assists': 'Assists',
    'totalTurnovers|turnovers': 'Turnovers',
    'steals': 'Steals',
    'blocks': 'Blocks',
    'pointsInPaint': 'Points in the paint',
    'fastBreakPoints': 'Fast break points',
    'turnoverPoints': 'Points off turnovers',
    'largestLead': 'Largest lead',
  },
  'Football': {
    'totalYards': 'Total yards',
    'netPassingYards': 'Passing yards',
    'rushingYards': 'Rushing yards',
    'turnovers': 'Turnovers',
    'possessionTime': 'Time of possession',
    'thirdDownEff': 'Third downs',
    'fourthDownEff': 'Fourth downs',
    'firstDowns': 'First downs',
    'redZoneAttempts': 'Red zone',
    'sacksYardsLost': 'Sacks against',
    'totalPenaltiesYards': 'Penalties',
  },
  'Hockey': {
    'shotsTotal': 'Shots',
    'powerPlayGoals+powerPlayOpportunities': 'Power plays',
    'faceoffsWon': 'Faceoffs won',
    'faceoffPercent': 'Faceoff %',
    'hits': 'Hits',
    'blockedShots': 'Blocked shots',
    'takeaways': 'Takeaways',
    'giveaways': 'Giveaways',
    'penaltyMinutes': 'Penalty minutes',
  },
  'Baseball': {
    'batting.hits': 'Hits',
    'batting.homeRuns': 'Home runs',
    'batting.walks': 'Walks',
    'batting.strikeouts': 'Strikeouts',
    'batting.runnersLeftOnBase': 'Left on base',
    'pitching.pitches': 'Pitches',
    'fielding.errors': 'Errors',
  },
};

/// Stats where the smaller number is the better one. Soccer keeps its own
/// marking as it was.
const fewerBetter = {
  'totalTurnovers|turnovers',
  'turnovers',
  'giveaways',
  'penaltyMinutes',
  'totalPenaltiesYards',
  'sacksYardsLost',
  'fielding.errors',
  'batting.strikeouts',
  'batting.runnersLeftOnBase',
};
