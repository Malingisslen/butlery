/// Swedish words and names one slip from a word the week's wish reads that are
/// words of their own, so `WishSlips` leaves them: "granska" is not
/// "franska". Found by asking the rule about the 200 000 most used words.
final Set<String> wordsNearWish =
    ('afton altid amerikan argon asken bryta budet bulkar bullard '
            'bulliga bullra bunch datter diner diners djinner donner '
            'donners ellis enola exton fatter fenton festat fets finner '
            'franck franka franks frankt granska gullar gårdag inner '
            'jordisk jordiska jordiskt kilda landbaserad lasta lundh lydig '
            'lydiga lydigt lynch lästa låsta matador mexikan mildra '
            'mordisk mordiska mordiskt nellis nordik nätbaserad pacta pager '
            'piazza plasta punch rater raton rinner sabba sacks seton shack '
            'sinner sinners sippor smack smäck snackis snask snäckö spank '
            'spänst stormkök sutton textbaserad textbaserat tryta täcks '
            'vevan villig villiga villigt ätter brodd groot kval tree tvåa wook '
            'brood gravad gravade gravat gravd grott melis plat platt plätt '
            'began fiskeri gravis')
        .split(' ')
        .toSet();
