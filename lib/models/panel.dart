import 'package:cloud_firestore/cloud_firestore.dart';
import 'report_constants.dart' show kBirimFiyat, kPanelLatitude, kPanelLongitude;
import 'solar_data.dart' show parseZdToDateTime;

/// Çoklu panel desteği için Firestore `paneller/{panelId}` veri modeli.
class Panel {
  final String id;
  final String ad;
  final double enlem;
  final double boylam;
  final double birimFiyat;
  final int olcumAraligiDk;
  final List<String> uyeUidler;
  final DateTime? olusturmaTarihi;
  final bool eskiYol;

  const Panel({
    required this.id,
    required this.ad,
    required this.enlem,
    required this.boylam,
    required this.birimFiyat,
    required this.olcumAraligiDk,
    required this.uyeUidler,
    this.olusturmaTarihi,
    this.eskiYol = false,
  });

  /// Sabit 'legacy' paneli örneği.
  static const String legacyId = 'legacy';

  factory Panel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return Panel.fromJson(doc.id, data);
  }

  factory Panel.fromJson(String id, Map<String, dynamic> json) {
    return Panel(
      id: id,
      ad: json['ad']?.toString() ?? '',
      enlem: (json['enlem'] as num?)?.toDouble() ?? 0.0,
      boylam: (json['boylam'] as num?)?.toDouble() ?? 0.0,
      birimFiyat: (json['birimFiyat'] as num?)?.toDouble() ?? 0.0,
      olcumAraligiDk: (json['olcumAraligiDk'] as num?)?.toInt() ?? 10,
      uyeUidler: (json['uyeUidler'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      olusturmaTarihi: parseZdToDateTime(json['olusturmaTarihi']),
      eskiYol: json['eskiYol'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'ad': ad,
        'enlem': enlem,
        'boylam': boylam,
        'birimFiyat': birimFiyat,
        'olcumAraligiDk': olcumAraligiDk,
        'uyeUidler': uyeUidler,
        if (olusturmaTarihi != null)
          'olusturmaTarihi': Timestamp.fromDate(olusturmaTarihi!),
        'eskiYol': eskiYol,
      };

  /// SharedPreferences ve çevrimdışı önbellekleme için id dahil JSON haritası.
  Map<String, dynamic> toMapWithId() => {
        'id': id,
        'ad': ad,
        'enlem': enlem,
        'boylam': boylam,
        'birimFiyat': birimFiyat,
        'olcumAraligiDk': olcumAraligiDk,
        'uyeUidler': uyeUidler,
        if (olusturmaTarihi != null)
          'olusturmaTarihi': olusturmaTarihi!.millisecondsSinceEpoch,
        'eskiYol': eskiYol,
      };

  /// Gün doğumu/batımı hesabında kullanılacak enlem. Panel belgesinde konum
  /// tanımlı değilse (0,0) varsayılan saha konumuna düşer.
  double get konumEnlem => _hasLocation ? enlem : kPanelLatitude;

  /// Gün doğumu/batımı hesabında kullanılacak boylam (bkz. [konumEnlem]).
  double get konumBoylam => _hasLocation ? boylam : kPanelLongitude;

  /// Gelir hesabında kullanılacak birim fiyat (TL/kWh). Tanımlı değilse
  /// varsayılan [kBirimFiyat] kullanılır.
  double get gecerliBirimFiyat => birimFiyat > 0 ? birimFiyat : kBirimFiyat;

  Panel withBirimFiyat(double value) => Panel(
        id: id,
        ad: ad,
        enlem: enlem,
        boylam: boylam,
        birimFiyat: value,
        olcumAraligiDk: olcumAraligiDk,
        uyeUidler: uyeUidler,
        olusturmaTarihi: olusturmaTarihi,
        eskiYol: eskiYol,
      );

  bool get _hasLocation => enlem != 0 || boylam != 0;

  bool isMember(String? uid) => uid != null && uyeUidler.contains(uid);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Panel &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          ad == other.ad &&
          enlem == other.enlem &&
          boylam == other.boylam &&
          birimFiyat == other.birimFiyat &&
          olcumAraligiDk == other.olcumAraligiDk &&
          eskiYol == other.eskiYol;

  @override
  int get hashCode => Object.hash(
        id,
        ad,
        enlem,
        boylam,
        birimFiyat,
        olcumAraligiDk,
        eskiYol,
      );
}
