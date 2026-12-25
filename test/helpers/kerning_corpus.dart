// Shared by cell_measurer_test (in Roboto) and the device scale test (in
// the phone's own font).

/// Names, places and dates as the table draws them, with the pairs Roboto
/// sets further apart than their letters ("rt", "(Y", "ET", "FT", "f)").
const _given = [
  'Martha', 'Robert', 'Fortuné', 'Yves', 'Wisline', 'Okello', 'Fabiola', //
  'Moïse', 'Ti Jean', 'Tatiana', 'Albert', 'Kurt', 'Yolette', 'Vladimir',
  'Faustin', 'Avril', 'Ernst', 'Fritz', 'Wesley', 'Jean-Baptiste', 'Ruth',
  'Lourdes', 'Áurea', 'Rose-Marthe', 'Thérèse', 'Yvrose', 'Gertrude',
];
const _family = [
  'Pierre', 'Saint-Fleur', 'Akello', 'Hernández', 'Wolff', 'Dorvil', //
  'Fortuna', 'Tavárez', 'Avertt', 'Yarborough', 'Lafortune', 'Wright',
  'Voltaire', 'Ty (Ti Tony)', 'Laporte', 'Martínez', 'Vázquez', 'Fyffe',
  'Tétreault', 'Ôkwera', 'Joseph', 'Étienne', 'Alberty', 'Hartford',
  'Petit-Frère', 'Wyatt', 'Fortt',
];
const _more = [
  '(Y)', 'ET', 'FT', 'f)', 'Delmas 33', 'Pétion-Ville', 'Comayagüela', //
  'Port-au-Prince', '4 Mar 1987 (37 years)', '21 months', 'Laroo, Gulu',
  'rtrtrtrtrt',
];
final List<String> kerningCorpus = [
  for (final g in _given)
    for (final f in _family) '$g $f',
  ..._more,
];
