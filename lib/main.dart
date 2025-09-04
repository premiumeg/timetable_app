import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:ui';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '시간표 조회',
      theme: ThemeData(
        primarySwatch: Colors.grey,
        fontFamily: 'NotoSans',
        scaffoldBackgroundColor: Colors.transparent,
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
      home: TimetableApp(),
      debugShowCheckedModeBanner: false,
    );
  }
}

// 데이터 모델
class School {
  final int id;
  final String region;
  final String schoolName;
  final int schoolId;

  School({
    required this.id,
    required this.region,
    required this.schoolName,
    required this.schoolId,
  });

  factory School.fromJson(List<dynamic> json) {
    return School(
      id: json[0] as int,
      region: json[1] as String? ?? '',
      schoolName: json[2] as String? ?? '',
      schoolId: json[3] as int,
    );
  }
}

class SubjectInfo {
  final String subject;
  final String teacher;
  final bool isChanged;

  SubjectInfo({
    required this.subject,
    required this.teacher,
    required this.isChanged,
  });
}

class Period {
  final String period;
  final String time;
  final List<SubjectInfo> days;

  Period({required this.period, required this.time, required this.days});
}

class TimetableData {
  final String title;
  final List<Period> periods;
  final String startDate;
  final String endDate;

  TimetableData({
    required this.title,
    required this.periods,
    this.startDate = '',
    this.endDate = '',
  });
}

// 로딩 페이지
class LoadingPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF8F9FA), Color(0xFFE9ECEF), Color(0xFFDEE2E6)],
          stops: [0.0, 0.5, 1.0],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFF6C757D), strokeWidth: 3),
            SizedBox(height: 16),
            Text(
              '데이터를 불러오는 중...',
              style: TextStyle(
                color: Color(0xFF6C757D),
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TimetableApp extends StatefulWidget {
  @override
  _TimetableAppState createState() => _TimetableAppState();
}

class _TimetableAppState extends State<TimetableApp>
    with SingleTickerProviderStateMixin {
  // 상태 변수들
  String currentPage = "search";
  String searchQuery = "";
  List<School> schools = [];
  TimetableData? timetableData;
  bool isLoading = false;
  String? error;
  School? selectedSchool;
  int grade = 1;
  int classNum = 1;
  Map<String, int> classCount = {};
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  final TextEditingController _searchController = TextEditingController();
  final String baseUrl = "http://210.204.157.152:3000";

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 500),
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
    _loadLastSelection();
    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  // 마지막 선택 저장
  Future<void> _saveLastSelection() async {
    final prefs = await SharedPreferences.getInstance();
    if (selectedSchool != null) {
      await prefs.setInt('lastSchoolId', selectedSchool!.id);
      await prefs.setString('lastSchoolName', selectedSchool!.schoolName);
      await prefs.setInt('lastGrade', grade);
      await prefs.setInt('lastClass', classNum);
    }
  }

  // 마지막 선택 불러오기
  Future<void> _loadLastSelection() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastSchoolId = prefs.getInt('lastSchoolId');
      final lastSchoolName = prefs.getString('lastSchoolName');
      final lastGrade = prefs.getInt('lastGrade');
      final lastClass = prefs.getInt('lastClass');

      if (lastSchoolId != null && lastSchoolName != null) {
        setState(() {
          selectedSchool = School(
            id: lastSchoolId,
            schoolName: lastSchoolName,
            region: '',
            schoolId: 0,
          );
          grade = lastGrade ?? 1;
          classNum = lastClass ?? 1;
          currentPage = "loading";
        });

        await fetchClassInfo(lastSchoolName);
        await loadTimetable(lastSchoolName, lastGrade ?? 1, lastClass ?? 1);
        setState(() {
          currentPage = "timetable";
        });
      }
    } catch (e) {
      print('마지막 선택 불러오기 실패: $e');
      setState(() {
        currentPage = "search";
      });
    }
  }

  // API 호출 함수들
  Future<void> searchSchools() async {
    setState(() {
      isLoading = true;
      error = null;
      currentPage = "loading";
    });

    try {
      final uri = Uri.parse(
        '$baseUrl/api/search?query=${Uri.encodeComponent(searchQuery)}',
      );
      final response = await http.get(uri);
      final data = json.decode(response.body);

      if (data["학교검색"] != null && data["학교검색"] is List) {
        final schoolsArray = data["학교검색"] as List;
        final processedSchools = schoolsArray
            .map<School?>((schoolData) {
              try {
                return School.fromJson(schoolData);
              } catch (e) {
                return null;
              }
            })
            .where(
              (school) =>
                  school != null &&
                  school.region.isNotEmpty &&
                  school.region != "지역" &&
                  school.schoolName.isNotEmpty &&
                  school.schoolId > 0,
            )
            .cast<School>()
            .toList();

        setState(() {
          schools = processedSchools;
          if (processedSchools.isEmpty) {
            error = "검색 결과가 없습니다.";
          }
        });
      } else {
        setState(() {
          error = "검색 결과가 없습니다.";
          schools = [];
        });
      }
    } catch (e) {
      setState(() {
        error = "검색 중 오류가 발생했습니다.";
        schools = [];
      });
    } finally {
      setState(() {
        isLoading = false;
        currentPage = "search";
      });
      _animationController.forward(from: 0);
    }
  }

  Future<void> loadTimetable(
    String schoolName,
    int gradeVal,
    int classVal,
  ) async {
    setState(() {
      isLoading = true;
      error = null;
      currentPage = "loading";
    });

    try {
      final uri = Uri.parse(
        '$baseUrl/api/timetable?schoolName=${Uri.encodeComponent(schoolName)}&grade=$gradeVal&class=$classVal',
      );
      final response = await http.get(uri);
      final data = json.decode(response.body);

      if (data['success'] == true && data['timetable'] != null) {
        setState(() {
          timetableData = TimetableData(
            title: data['timetable']['title'] ?? '$gradeVal학년 $classVal반 시간표',
            startDate: data['timetable']['startDate'] as String? ?? '',
            endDate: data['timetable']['endDate'] as String? ?? '',
            periods: (data['timetable']['periods'] as List? ?? [])
                .map<Period>(
                  (period) => Period(
                    period: period['period'] ?? '',
                    time: period['time'] ?? '',
                    days: (period['days'] as List? ?? [])
                        .map<SubjectInfo>(
                          (day) => SubjectInfo(
                            subject: day['subject'] ?? '',
                            teacher: day['teacher'] ?? '',
                            isChanged: day['isChanged'] ?? false,
                          ),
                        )
                        .toList(),
                  ),
                )
                .toList(),
          );
        });
      } else {
        setState(() {
          error = "시간표 데이터를 불러올 수 없습니다.";
        });
      }
    } catch (e) {
      setState(() {
        error = "시간표 로딩 중 오류 발생";
      });
    } finally {
      setState(() {
        isLoading = false;
        currentPage = "timetable";
      });
      _animationController.forward(from: 0);
    }
  }

  Future<void> fetchClassInfo(String schoolName) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/timetable?schoolName=$schoolName'),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['mode'] == 'grade_class') {
          setState(() {
            classCount = Map<String, int>.from(
              data['classes'].map(
                (key, value) => MapEntry(key.toString(), value as int),
              ),
            );
          });
        }
      }
    } catch (e) {
      print('학급 정보 조회 중 오류 발생: $e');
    }
  }

  void handleSchoolSelect(School school) async {
    setState(() {
      selectedSchool = school;
      grade = 1;
      classNum = 1;
      currentPage = "loading";
    });
    await fetchClassInfo(school.schoolName);
    await loadTimetable(school.schoolName, 1, 1);
    await _saveLastSelection();
    _animationController.forward(from: 0);
  }

  void goBackToSearch() {
    setState(() {
      currentPage = "search";
      selectedSchool = null;
      timetableData = null;
      error = null;
    });
    _animationController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: currentPage == "loading"
            ? LoadingPage()
            : currentPage == "search"
            ? _buildSearchPage()
            : selectedSchool != null
            ? _buildTimetablePage()
            : Container(),
      ),
    );
  }

  Widget _buildSearchPage() {
    return SingleChildScrollView(
      child: Container(
        constraints: BoxConstraints(
          minHeight: MediaQuery.of(context).size.height,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF8F9FA), Color(0xFFE9ECEF), Color(0xFFDEE2E6)],
            stops: [0.0, 0.5, 1.0],
          ),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 헤더 섹션
              Column(
                children: [
                  SizedBox(height: 20),
                  Container(
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 24,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.schedule_rounded,
                      size: 32,
                      color: Color(0xFF495057),
                    ),
                  ),
                  SizedBox(height: 24),
                  Text(
                    '시간표 조회',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF212529),
                      letterSpacing: -0.5,
                    ),
                  ),
                  SizedBox(height: 12),
                  Container(
                    constraints: BoxConstraints(maxWidth: 320),
                    child: Text(
                      '학교를 검색하여 실시간 시간표를 확인하세요',
                      style: TextStyle(
                        color: Color(0xFF6C757D),
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                        height: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 40),

              // 검색 카드
              Container(
                constraints: BoxConstraints(maxWidth: 400),
                child: Card(
                  color: Colors.white,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Color(0xFFE9ECEF), width: 1.5),
                    ),
                    padding: EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: Color(0xFFF8F9FA),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Color(0xFFDEE2E6)),
                          ),
                          child: TextField(
                            controller: _searchController,
                            onChanged: (value) {
                              setState(() {
                                searchQuery = value;
                              });
                            },
                            onSubmitted: (value) {
                              FocusScope.of(context).unfocus();
                              searchSchools();
                            },
                            decoration: InputDecoration(
                              hintText: '학교명을 입력하세요 (예: 신송)',
                              hintStyle: TextStyle(
                                color: Color(0xFF6C757D),
                                fontSize: 15,
                              ),
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.all(16),
                              prefixIcon: Padding(
                                padding: EdgeInsets.all(12),
                                child: Icon(
                                  Icons.search_rounded,
                                  color: Color(0xFF6C757D),
                                  size: 20,
                                ),
                              ),
                            ),
                            style: TextStyle(
                              color: Color(0xFF212529),
                              fontSize: 15,
                            ),
                          ),
                        ),
                        SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton(
                            onPressed: isLoading
                                ? null
                                : () {
                                    FocusScope.of(context).unfocus();
                                    searchSchools();
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: isLoading
                                  ? Color(0xFFADB5BD)
                                  : Color(0xFF495057),
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: Color(0xFFADB5BD),
                            ),
                            child: isLoading
                                ? Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                                Colors.white,
                                              ),
                                        ),
                                      ),
                                      SizedBox(width: 12),
                                      Text(
                                        '검색 중...',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    '검색하기',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(height: 24),

              // 에러 메시지
              if (error != null)
                Container(
                  constraints: BoxConstraints(maxWidth: 400),
                  child: Card(
                    color: Color(0xFFF8F9FA),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Color(0xFFE9ECEF)),
                      ),
                      padding: EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            padding: EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Color(0xFFDEE2E6),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.warning_rounded,
                              color: Color(0xFF6C757D),
                              size: 16,
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              error!,
                              style: TextStyle(
                                color: Color(0xFF6C757D),
                                fontWeight: FontWeight.w500,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // 검색 결과
              if (schools.isNotEmpty) ...[
                SizedBox(height: 24),
                Container(
                  constraints: BoxConstraints(maxWidth: 400),
                  child: Card(
                    color: Colors.white,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Color(0xFFE9ECEF)),
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Color(0xFFF8F9FA),
                              borderRadius: BorderRadius.only(
                                topLeft: Radius.circular(16),
                                topRight: Radius.circular(16),
                              ),
                              border: Border(
                                bottom: BorderSide(color: Color(0xFFE9ECEF)),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Color(0xFF495057),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.school_rounded,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                ),
                                SizedBox(width: 12),
                                Text(
                                  '검색 결과',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF495057),
                                  ),
                                ),
                                Spacer(),
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Color(0xFF495057),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${schools.length}개',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            constraints: BoxConstraints(maxHeight: 320),
                            child: ListView.separated(
                              shrinkWrap: true,
                              padding: EdgeInsets.all(16),
                              itemCount: schools.length,
                              separatorBuilder: (context, index) =>
                                  SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final school = schools[index];
                                return Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () => handleSchoolSelect(school),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: Color(0xFFFAFAFA),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: Color(0xFFE9ECEF),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: Color(0xFFE9ECEF),
                                              ),
                                            ),
                                            child: Icon(
                                              Icons.location_on_rounded,
                                              color: Color(0xFF6C757D),
                                              size: 20,
                                            ),
                                          ),
                                          SizedBox(width: 16),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  school.schoolName,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF212529),
                                                    fontSize: 15,
                                                  ),
                                                ),
                                                SizedBox(height: 4),
                                                Text(
                                                  school.region,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    color: Color(0xFF6C757D),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Container(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Color(0xFFE9ECEF),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              school.schoolId.toString(),
                                              style: TextStyle(
                                                color: Color(0xFF6C757D),
                                                fontSize: 11,
                                                fontFamily: 'monospace',
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimetablePage() {
    final days = ["월", "화", "수", "목", "금"];

    return SingleChildScrollView(
      child: Container(
        constraints: BoxConstraints(
          minHeight: MediaQuery.of(context).size.height,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF8F9FA), Color(0xFFE9ECEF), Color(0xFFDEE2E6)],
            stops: [0.0, 0.5, 1.0],
          ),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            children: [
              // 헤더
              Container(
                margin: EdgeInsets.only(bottom: 24),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Color(0xFFE9ECEF)),
                      ),
                      child: ElevatedButton.icon(
                        onPressed: goBackToSearch,
                        icon: Icon(Icons.arrow_back_rounded, size: 18),
                        label: Text(
                          '검색',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Color(0xFF495057),
                          padding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                    Text(
                      '시간표',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF212529),
                        letterSpacing: -0.5,
                      ),
                    ),
                    SizedBox(width: 90),
                  ],
                ),
              ),

              // 학교 정보 및 컨트롤
              if (selectedSchool != null)
                Container(
                  margin: EdgeInsets.only(bottom: 24),
                  child: Card(
                    color: Colors.white,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Color(0xFFE9ECEF)),
                      ),
                      padding: EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Color(0xFFF8F9FA),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: Color(0xFFE9ECEF)),
                                ),
                                child: Icon(
                                  Icons.school_rounded,
                                  color: Color(0xFF495057),
                                  size: 16,
                                ),
                              ),
                              SizedBox(width: 12),
                              Text(
                                selectedSchool!.schoolName,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF212529),
                                ),
                              ),
                              SizedBox(width: 8),
                              Container(
                                decoration: BoxDecoration(
                                  color: Color(0xFFF8F9FA),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Color(0xFFE9ECEF)),
                                ),
                                child: IconButton(
                                  onPressed: () async {
                                    await loadTimetable(
                                      selectedSchool!.schoolName,
                                      grade,
                                      classNum,
                                    );
                                  },
                                  icon: Icon(
                                    Icons.refresh_rounded,
                                    size: 18,
                                    color: Color(0xFF6C757D),
                                  ),
                                  tooltip: '시간표 새로고침',
                                  style: IconButton.styleFrom(
                                    padding: EdgeInsets.all(8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (timetableData != null &&
                              timetableData!.startDate.isNotEmpty) ...[
                            SizedBox(height: 12),
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Color(0xFFF8F9FA),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Color(0xFFE9ECEF)),
                              ),
                              child: Text(
                                '${timetableData!.startDate} ~ ${timetableData!.endDate}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF6C757D),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                          SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  color: Color(0xFFF8F9FA),
                                  border: Border.all(color: Color(0xFFE9ECEF)),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: PopupMenuButton<int>(
                                  color: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  position: PopupMenuPosition.under,
                                  elevation: 8,
                                  offset: Offset(0, 8),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '${grade}학년',
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: Color(0xFF495057),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        SizedBox(width: 6),
                                        Icon(
                                          Icons.expand_more_rounded,
                                          color: Color(0xFF6C757D),
                                          size: 18,
                                        ),
                                      ],
                                    ),
                                  ),
                                  itemBuilder: (context) => [1, 2, 3]
                                      .where(
                                        (g) => classCount.containsKey(
                                          g.toString(),
                                        ),
                                      )
                                      .map(
                                        (g) => PopupMenuItem<int>(
                                          value: g,
                                          child: Container(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: g == grade
                                                  ? Color(0xFFF8F9FA)
                                                  : Colors.transparent,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              '${g}학년',
                                              style: TextStyle(
                                                fontSize: 14,
                                                color: g == grade
                                                    ? Color(0xFF495057)
                                                    : Color(0xFF6C757D),
                                                fontWeight: g == grade
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onSelected: (newGrade) async {
                                    setState(() {
                                      grade = newGrade;
                                    });
                                    await loadTimetable(
                                      selectedSchool!.schoolName,
                                      newGrade,
                                      classNum,
                                    );
                                    await _saveLastSelection();
                                  },
                                ),
                              ),
                              SizedBox(width: 16),
                              Container(
                                decoration: BoxDecoration(
                                  color: Color(0xFFF8F9FA),
                                  border: Border.all(color: Color(0xFFE9ECEF)),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: PopupMenuButton<int>(
                                  color: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  position: PopupMenuPosition.under,
                                  elevation: 8,
                                  offset: Offset(0, 8),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '${classNum}반',
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: Color(0xFF495057),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        SizedBox(width: 6),
                                        Icon(
                                          Icons.expand_more_rounded,
                                          color: Color(0xFF6C757D),
                                          size: 18,
                                        ),
                                      ],
                                    ),
                                  ),
                                  itemBuilder: (context) =>
                                      List.generate(
                                            classCount[grade.toString()] ?? 1,
                                            (i) => i + 1,
                                          )
                                          .map(
                                            (c) => PopupMenuItem<int>(
                                              value: c,
                                              child: Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 8,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: c == classNum
                                                      ? Color(0xFFF8F9FA)
                                                      : Colors.transparent,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  '${c}반',
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    color: c == classNum
                                                        ? Color(0xFF495057)
                                                        : Color(0xFF6C757D),
                                                    fontWeight: c == classNum
                                                        ? FontWeight.w600
                                                        : FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                  onSelected: (newClass) async {
                                    setState(() {
                                      classNum = newClass;
                                    });
                                    await loadTimetable(
                                      selectedSchool!.schoolName,
                                      grade,
                                      newClass,
                                    );
                                    await _saveLastSelection();
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // 에러 메시지
              if (error != null) ...[
                Container(
                  constraints: BoxConstraints(maxWidth: 400),
                  margin: EdgeInsets.only(bottom: 24),
                  child: Card(
                    color: Color(0xFFF8F9FA),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Color(0xFFE9ECEF)),
                      ),
                      padding: EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            padding: EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Color(0xFFDEE2E6),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.warning_rounded,
                              color: Color(0xFF6C757D),
                              size: 16,
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              error!,
                              style: TextStyle(
                                color: Color(0xFF6C757D),
                                fontWeight: FontWeight.w500,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],

              // 시간표
              if (timetableData != null)
                Container(
                  padding: EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        children: [
                          Container(
                            width: 40,
                            height: 32,
                            decoration: BoxDecoration(
                              color: Color(0xFFF8F9FA),
                              border: Border.all(color: Color(0xFFDEE2E6)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Center(
                              child: Text(
                                '교시',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 10,
                                  color: Color(0xFF495057),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 3),
                          ...timetableData!.periods.map((period) {
                            return Container(
                              margin: EdgeInsets.only(bottom: 3),
                              width: 40,
                              height: 48,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                border: Border.all(color: Color(0xFFE9ECEF)),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    period.period,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 10,
                                      color: Color(0xFF212529),
                                    ),
                                  ),
                                  if (period.time.isNotEmpty) ...[
                                    SizedBox(height: 2),
                                    Text(
                                      period.time,
                                      style: TextStyle(
                                        fontSize: 7,
                                        color: Color(0xFF6C757D),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          }).toList(),
                        ],
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Column(
                            children: [
                              Row(
                                children: days
                                    .map(
                                      (day) => Container(
                                        width: 52,
                                        height: 32,
                                        margin: EdgeInsets.only(left: 3),
                                        decoration: BoxDecoration(
                                          color: Color(0xFFF8F9FA),
                                          border: Border.all(
                                            color: Color(0xFFDEE2E6),
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Center(
                                          child: Text(
                                            day,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 11,
                                              color: Color(0xFF495057),
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                              SizedBox(height: 3),
                              ...timetableData!.periods.map((period) {
                                return Container(
                                  margin: EdgeInsets.only(bottom: 3),
                                  child: Row(
                                    children: period.days.map((subject) {
                                      return Container(
                                        width: 52,
                                        height: 48,
                                        margin: EdgeInsets.only(left: 3),
                                        decoration: BoxDecoration(
                                          color: subject.isChanged
                                              ? Color(0xFFF1F3F5)
                                              : Colors.white,
                                          border: Border.all(
                                            color: subject.isChanged
                                                ? Color(0xFFDEE2E6)
                                                : Color(0xFFE9ECEF),
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: EdgeInsets.all(4),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Text(
                                                subject.subject.isEmpty
                                                    ? '-'
                                                    : subject.subject,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 9,
                                                  color: Color(0xFF212529),
                                                ),
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              if (subject
                                                  .teacher
                                                  .isNotEmpty) ...[
                                                SizedBox(height: 2),
                                                Text(
                                                  subject.teacher,
                                                  style: TextStyle(
                                                    fontSize: 7,
                                                    color: Color(0xFF6C757D),
                                                  ),
                                                  textAlign: TextAlign.center,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                );
                              }).toList(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
