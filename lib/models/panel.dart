import 'package:cloud_firestore/cloud_firestore.dart';
import 'report_constants.dart' show kBirimFiyat, kIzleyiciMaxRaporAy, kPanelLatitude, kPanelLongitude;
import 'solar_data.dart' show parseZdToDateTime;

/// Kullanıcının bir paneldeki yetkisi (`paneller/{id}.roller[uid]`).
enum PanelRole {
  sahip('Sahip', 'Her şeyi yapar, kullanıcıları ve rolleri yönetir'),
  yonetici('Yönetici', 'Verileri görür, rapor hesaplar ve panel ayarlarını değiştirir'),
  izleyici('İzleyici', 'Verileri görür, rapor hesaplar, Excel ve PDF indirir');

  final String label;
  final String description;
  const PanelRole(this.label, this.description);

  /// Birim fiyat, kalibrasyon ve özet kayıtlarını değiştirebilir mi?
  bool get canEdit => this != izleyici;

  /// Rapor ve Excel aralığı en fazla kaç ay olabilir? null: sınırsız.
  /// İzleyici özet kaydetmediğinden uzun raporlar okuma kotasını tüketir.
  int? get maxReportMonths => this == izleyici ? kIzleyiciMaxRaporAy : null;

  /// Güvenlik kurallarındaki `rolu` ile aynı: `roller` alanı olmayan eski
  /// panellerde ilk üye sahip, diğerleri izleyicidir.
  static PanelRole of(String? uid, {required List<String> uyeUidler, Map<String, String>? roller}) {
    if (uid == null || !uyeUidler.contains(uid)) return izleyici;
    if (roller == null) return uyeUidler.first == uid ? sahip : izleyici;
    return values.asNameMap()[roller[uid]] ?? izleyici;
  }

  static Map<String, String>? parseMap(Object? json) =>
      json is Map ? json.map((k, v) => MapEntry(k.toString(), v.toString())) : null;
}

/// Çoklu panel desteği için Firestore `paneller/{panelId}` veri modeli.
class Panel {
  final String id;
  final String ad;
  final double enlem;
  final double boylam;
  final double birimFiyat;
  final int olcumAraligiDk;
  final List<String> uyeUidler;
  final Map<String, String>? roller;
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
    this.roller,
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
      roller: PanelRole.parseMap(json['roller']),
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
        if (roller != null) 'roller': roller,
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
        if (roller != null) 'roller': roller,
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
        roller: roller,
        olusturmaTarihi: olusturmaTarihi,
        eskiYol: eskiYol,
      );

  bool get _hasLocation => enlem != 0 || boylam != 0;

  PanelRole roleOf(String? uid) => PanelRole.of(uid, uyeUidler: uyeUidler, roller: roller);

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
