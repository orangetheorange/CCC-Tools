import Foundation

/// Standard, complete C++ templates for the CCC (each one compiles and runs on its sample).
enum AlgorithmLibrary {
    static func algorithm(_ id: String) -> Algorithm? { all.first { $0.id == id } }

    static func grouped() -> [(level: AlgoLevel, items: [Algorithm])] {
        AlgoLevel.allCases.compactMap { lvl in
            let items = all.filter { $0.level == lvl }
            return items.isEmpty ? nil : (lvl, items)
        }
    }

    static let all: [Algorithm] = [
        // MARK: - S1
        Algorithm(
            id: "template", name: "Contest Template & Fast I/O", category: .basics, level: .s1,
            time: "O(n)",
            summary: "The starting file for every problem: fast input/output and the usual includes.",
            notes: ["Always turn off sync with stdio. Slow cin/cout can cause TLE on big inputs",
                    "Use long long when sums can pass about 2·10⁹",
                    "Print with \"\\n\", not endl (endl flushes and is slow)"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n;
                cin >> n;
                vector<ll> a(n);
                for (auto& x : a) cin >> x;

                ll sum = 0;
                for (ll x : a) sum += x;
                cout << sum << "\n";
                return 0;
            }
            """#,
            sampleInput: "3\n1 2 3\n", sampleOutput: "6\n",
            problems: [ProblemRef(code: "ccc23s1", name: "Trianglane"),
                       ProblemRef(code: "ccc21s1", name: "Crazy Fencing"),
                       ProblemRef(code: "ccc19s1", name: "Flipper")]
        ),

        // MARK: - S2
        Algorithm(
            id: "sorting", name: "Sorting with a Custom Comparator", category: .basics, level: .s2,
            time: "O(n log n)",
            summary: "Sort records by several keys, e.g. score descending, then name ascending.",
            notes: ["Comparator must use < or >, never <= (strict weak ordering)",
                    "Sorting pairs/tuples compares the first element, then the second, …"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n;
                cin >> n;
                vector<pair<string, int>> people(n);   // (name, score)
                for (auto& [name, score] : people) cin >> name >> score;

                sort(people.begin(), people.end(), [](const auto& a, const auto& b) {
                    if (a.second != b.second) return a.second > b.second;   // higher score first
                    return a.first < b.first;                                // then by name
                });

                for (auto& [name, score] : people) cout << name << "\n";
                return 0;
            }
            """#,
            sampleInput: "3\nbob 90\nalice 90\ncarl 85\n", sampleOutput: "alice\nbob\ncarl\n",
            problems: [ProblemRef(code: "ccc20s1", name: "Surmising a Sprinter's Speed")]
        ),
        Algorithm(
            id: "counting", name: "Counting with Maps", category: .structures, level: .s2,
            time: "O(n log n)",
            summary: "Count occurrences with map / unordered_map, then answer from the counts.",
            notes: ["cnt[x] on a map inserts x if missing. Use cnt.count(x) to only check",
                    "If values are small (≤ 10⁶) a plain vector<int> is faster"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n;
                cin >> n;
                map<string, int> cnt;                  // sorted by key
                for (int i = 0; i < n; i++) {
                    string w;
                    cin >> w;
                    cnt[w]++;
                }
                for (auto& [word, c] : cnt) cout << word << " " << c << "\n";
                return 0;
            }
            """#,
            sampleInput: "5\napple\nbanana\napple\ncherry\nbanana\n", sampleOutput: "apple 2\nbanana 2\ncherry 1\n",
            problems: [ProblemRef(code: "ccc22s2", name: "Good Groups"),
                       ProblemRef(code: "ccc21s2", name: "Modern Art")]
        ),
        Algorithm(
            id: "prefix-sums", name: "Prefix Sums", category: .basics, level: .s2,
            time: "O(n) build, O(1) per query",
            summary: "Answer range-sum queries instantly: sum(l..r) = pre[r] − pre[l−1].",
            notes: ["Make pre one longer than the array so pre[0] = 0",
                    "2D version: P[i][j] = a + P[i-1][j] + P[i][j-1] − P[i-1][j-1]"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, q;
                cin >> n >> q;
                vector<ll> pre(n + 1, 0);              // pre[i] = a[1] + ... + a[i]
                for (int i = 1; i <= n; i++) {
                    ll x;
                    cin >> x;
                    pre[i] = pre[i - 1] + x;
                }
                while (q--) {
                    int l, r;                           // 1-indexed, inclusive
                    cin >> l >> r;
                    cout << pre[r] - pre[l - 1] << "\n";
                }
                return 0;
            }
            """#,
            sampleInput: "5 3\n1 2 3 4 5\n1 3\n2 5\n4 4\n", sampleOutput: "6\n14\n4\n",
            problems: [ProblemRef(code: "ccc22s4", name: "Good Triplets"),
                       ProblemRef(code: "ccc20s4", name: "Swapping Seats")]
        ),
        Algorithm(
            id: "complete-search", name: "Complete Search (Subsets)", category: .search, level: .s2,
            time: "O(2ⁿ · n)",
            summary: "Try every subset with a bitmask. Use it when n ≤ 20, and for the small subtasks on S3/S4.",
            notes: ["2²⁰ ≈ 10⁶ subsets is fine; 2³⁰ is not",
                    "For every ordering use next_permutation on a sorted array (n ≤ 10)"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, target;
                cin >> n >> target;
                vector<int> a(n);
                for (auto& x : a) cin >> x;

                int ways = 0;
                for (int mask = 0; mask < (1 << n); mask++) {
                    int sum = 0;
                    for (int i = 0; i < n; i++)
                        if (mask >> i & 1) sum += a[i];
                    if (sum == target) ways++;
                }
                cout << ways << "\n";
                return 0;
            }
            """#,
            sampleInput: "4 5\n1 2 3 4\n", sampleOutput: "2\n",
            problems: [ProblemRef(code: "ccc23s2", name: "Symmetric Mountains"),
                       ProblemRef(code: "ccc19s3", name: "Arithmetic Square")]
        ),
        Algorithm(
            id: "number-theory", name: "GCD, LCM, Sieve & Fast Power", category: .math, level: .s2,
            time: "Sieve O(N log log N), power O(log e)",
            summary: "The number-theory toolkit: gcd/lcm, all primes up to N, and b^e mod m.",
            notes: ["lcm(a, b) = a / gcd(a, b) * b (divide first to avoid overflow)",
                    "Mark j from i*i in the sieve; use long long for i*i"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            ll power(ll b, ll e, ll m) {
                ll r = 1;
                b %= m;
                while (e > 0) {
                    if (e & 1) r = r * b % m;
                    b = b * b % m;
                    e >>= 1;
                }
                return r;
            }

            int main() {
                ll a, b;
                int N;
                cin >> a >> b >> N;

                ll g = gcd(a, b);
                cout << g << "\n";                  // gcd
                cout << a / g * b << "\n";          // lcm

                vector<bool> isPrime(N + 1, true);
                isPrime[0] = isPrime[1] = false;
                for (ll i = 2; i * i <= N; i++)
                    if (isPrime[i])
                        for (ll j = i * i; j <= N; j += i) isPrime[j] = false;
                cout << count(isPrime.begin(), isPrime.end(), true) << "\n";   // primes <= N

                cout << power(2, 10, 1'000'000'007) << "\n";
                return 0;
            }
            """#,
            sampleInput: "12 18 30\n", sampleOutput: "6\n36\n10\n1024\n",
            problems: [ProblemRef(code: "ccc19s2", name: "Pretty Average Primes")]
        ),

        // MARK: - S3
        Algorithm(
            id: "binary-search", name: "Binary Search on the Answer", category: .search, level: .s3,
            time: "O(n log(maxAnswer))",
            summary: "When \"can we do it in T?\" is monotone, binary search the smallest T that works.",
            notes: ["Write check(T) first, then the search around it",
                    "Pick hi big enough that check(hi) is surely true; watch overflow inside check"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int n;
            ll m;
            vector<ll> t;

            // Can the machines make at least m items in T seconds?
            bool check(ll T) {
                ll made = 0;
                for (ll x : t) {
                    made += T / x;
                    if (made >= m) return true;
                }
                return false;
            }

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                cin >> n >> m;
                t.resize(n);
                for (auto& x : t) cin >> x;

                ll lo = 1, hi = (ll)2e18;
                while (lo < hi) {
                    ll mid = lo + (hi - lo) / 2;
                    if (check(mid)) hi = mid;      // mid works, try smaller
                    else lo = mid + 1;             // mid too small
                }
                cout << lo << "\n";
                return 0;
            }
            """#,
            sampleInput: "3 7\n3 2 5\n", sampleOutput: "8\n",
            problems: [ProblemRef(code: "ccc21s3", name: "Lunch Concert")]
        ),
        Algorithm(
            id: "bfs-grid", name: "BFS on a Grid", category: .search, level: .s3,
            time: "O(R · C)",
            summary: "Fewest steps from S to E in a grid with walls.",
            notes: ["Mark a cell visited when you push it, not when you pop it",
                    "Multi-source BFS: push every start cell with distance 0"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int R, C;
                cin >> R >> C;
                vector<string> g(R);
                for (auto& row : g) cin >> row;

                vector<vector<int>> dist(R, vector<int>(C, -1));
                queue<pair<int, int>> q;
                for (int r = 0; r < R; r++)
                    for (int c = 0; c < C; c++)
                        if (g[r][c] == 'S') { dist[r][c] = 0; q.push({r, c}); }

                int dr[] = {1, -1, 0, 0}, dc[] = {0, 0, 1, -1};
                while (!q.empty()) {
                    auto [r, c] = q.front();
                    q.pop();
                    if (g[r][c] == 'E') { cout << dist[r][c] << "\n"; return 0; }
                    for (int k = 0; k < 4; k++) {
                        int nr = r + dr[k], nc = c + dc[k];
                        if (nr < 0 || nr >= R || nc < 0 || nc >= C) continue;
                        if (g[nr][nc] == '#' || dist[nr][nc] != -1) continue;
                        dist[nr][nc] = dist[r][c] + 1;
                        q.push({nr, nc});
                    }
                }
                cout << -1 << "\n";                 // E unreachable
                return 0;
            }
            """#,
            sampleInput: "4 5\nS.#..\n..#.#\n....E\n.#...\n", sampleOutput: "6\n",
            problems: [ProblemRef(code: "ccc18s3", name: "RoboThieves"),
                       ProblemRef(code: "ccc20s2", name: "Escape Room")]
        ),
        Algorithm(
            id: "bfs-graph", name: "BFS on a Graph", category: .search, level: .s3,
            time: "O(N + M)",
            summary: "Shortest path (number of edges) from node 1 to every node in an unweighted graph.",
            notes: ["Adjacency list: vector<vector<int>> adj(n + 1)",
                    "Run it on the reversed graph to get distances TO a node"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, m;
                cin >> n >> m;
                vector<vector<int>> adj(n + 1);
                for (int i = 0; i < m; i++) {
                    int a, b;
                    cin >> a >> b;
                    adj[a].push_back(b);
                    adj[b].push_back(a);            // remove for a directed graph
                }

                vector<int> dist(n + 1, -1);
                queue<int> q;
                dist[1] = 0;
                q.push(1);
                while (!q.empty()) {
                    int u = q.front();
                    q.pop();
                    for (int v : adj[u])
                        if (dist[v] == -1) {
                            dist[v] = dist[u] + 1;
                            q.push(v);
                        }
                }
                for (int i = 1; i <= n; i++) cout << dist[i] << (i == n ? "\n" : " ");
                return 0;
            }
            """#,
            sampleInput: "5 4\n1 2\n2 3\n1 4\n4 3\n", sampleOutput: "0 1 2 1 -1\n",
            problems: [ProblemRef(code: "ccc21s4", name: "Daily Commute"),
                       ProblemRef(code: "ccc13s4", name: "Who is Taller?")]
        ),
        Algorithm(
            id: "dfs", name: "DFS & Connected Components", category: .search, level: .s3,
            time: "O(N + M)",
            summary: "Visit everything reachable from a node; count the separate groups in a graph.",
            notes: ["Recursion depth can reach N. For N near 10⁶ use an explicit stack",
                    "Same code does flood fill on grids (neighbours = 4 directions)"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            vector<vector<int>> adj;
            vector<bool> seen;

            void dfs(int u) {
                seen[u] = true;
                for (int v : adj[u])
                    if (!seen[v]) dfs(v);
            }

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, m;
                cin >> n >> m;
                adj.assign(n + 1, {});
                seen.assign(n + 1, false);
                for (int i = 0; i < m; i++) {
                    int a, b;
                    cin >> a >> b;
                    adj[a].push_back(b);
                    adj[b].push_back(a);
                }

                int components = 0;
                for (int u = 1; u <= n; u++)
                    if (!seen[u]) {
                        components++;
                        dfs(u);
                    }
                cout << components << "\n";
                return 0;
            }
            """#,
            sampleInput: "6 3\n1 2\n2 3\n4 5\n", sampleOutput: "3\n",
            problems: [ProblemRef(code: "ccc16s3", name: "Phonomenal Reviews"),
                       ProblemRef(code: "ccc24s4", name: "Painting Roads")]
        ),
        Algorithm(
            id: "difference-array", name: "Difference Array (Range Updates)", category: .basics, level: .s3,
            time: "O(n + q)",
            summary: "Add v to a whole range in O(1); rebuild the array once at the end.",
            notes: ["diff[l] += v and diff[r+1] -= v, then take a running sum",
                    "2D: update four corners, then 2D prefix sums"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, q;
                cin >> n >> q;
                vector<ll> diff(n + 2, 0);
                while (q--) {
                    int l, r;
                    ll v;
                    cin >> l >> r >> v;                 // add v to a[l..r], 1-indexed
                    diff[l] += v;
                    diff[r + 1] -= v;
                }
                ll run = 0;
                for (int i = 1; i <= n; i++) {
                    run += diff[i];
                    cout << run << (i == n ? "\n" : " ");
                }
                return 0;
            }
            """#,
            sampleInput: "5 3\n1 3 2\n2 5 1\n5 5 10\n", sampleOutput: "2 3 3 1 11\n",
            problems: [ProblemRef(code: "ccc14s4", name: "Tinted Glass Window"),
                       ProblemRef(code: "ccc21s2", name: "Modern Art")]
        ),
        Algorithm(
            id: "two-pointers", name: "Two Pointers / Sliding Window", category: .basics, level: .s3,
            time: "O(n)",
            summary: "Longest subarray with sum ≤ K, moving a left and right pointer forward only.",
            notes: ["Works because all values are non-negative: shrinking never hurts validity",
                    "Fixed-size window: add a[i], remove a[i - k]"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n;
                ll K;
                cin >> n >> K;
                vector<ll> a(n);
                for (auto& x : a) cin >> x;

                int best = 0;
                ll sum = 0;
                for (int l = 0, r = 0; r < n; r++) {
                    sum += a[r];
                    while (sum > K) sum -= a[l++];
                    best = max(best, r - l + 1);
                }
                cout << best << "\n";
                return 0;
            }
            """#,
            sampleInput: "6 7\n2 1 3 4 1 1\n", sampleOutput: "3\n",
            problems: [ProblemRef(code: "ccc20s3", name: "Searching for Strings")]
        ),
        Algorithm(
            id: "greedy-intervals", name: "Greedy: Interval Scheduling", category: .basics, level: .s3,
            time: "O(n log n)",
            summary: "Pick the most non-overlapping intervals: sort by end time, take whatever fits.",
            notes: ["Prove a greedy (exchange argument) or test it against brute force on small cases"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n;
                cin >> n;
                vector<pair<int, int>> iv(n);          // [start, end)
                for (auto& [s, e] : iv) cin >> s >> e;

                sort(iv.begin(), iv.end(), [](auto& a, auto& b) { return a.second < b.second; });

                int count = 0, lastEnd = INT_MIN;
                for (auto [s, e] : iv)
                    if (s >= lastEnd) {
                        count++;
                        lastEnd = e;
                    }
                cout << count << "\n";
                return 0;
            }
            """#,
            sampleInput: "4\n1 3\n2 5\n4 6\n6 8\n", sampleOutput: "3\n",
            problems: [ProblemRef(code: "ccc22s3", name: "Good Samples")]
        ),

        // MARK: - S4
        Algorithm(
            id: "dijkstra", name: "Dijkstra", category: .graphs, level: .s4,
            time: "O((N + M) log N)",
            summary: "Shortest paths from node 1 with non-negative edge weights.",
            notes: ["Skip stale heap entries (d > dist[u])",
                    "Negative weights → use Bellman-Ford",
                    "Extra state (fuel, tickets…)? Make the node a pair and run the same code"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, m;
                cin >> n >> m;
                vector<vector<pair<int, ll>>> adj(n + 1);   // (to, weight)
                for (int i = 0; i < m; i++) {
                    int a, b;
                    ll w;
                    cin >> a >> b >> w;
                    adj[a].push_back({b, w});
                    adj[b].push_back({a, w});
                }

                const ll INF = LLONG_MAX;
                vector<ll> dist(n + 1, INF);
                priority_queue<pair<ll, int>, vector<pair<ll, int>>, greater<>> pq;
                dist[1] = 0;
                pq.push({0, 1});
                while (!pq.empty()) {
                    auto [d, u] = pq.top();
                    pq.pop();
                    if (d > dist[u]) continue;
                    for (auto [v, w] : adj[u])
                        if (dist[u] + w < dist[v]) {
                            dist[v] = dist[u] + w;
                            pq.push({dist[v], v});
                        }
                }
                for (int i = 1; i <= n; i++)
                    cout << (dist[i] == INF ? -1 : dist[i]) << (i == n ? "\n" : " ");
                return 0;
            }
            """#,
            sampleInput: "4 5\n1 2 4\n1 3 1\n3 2 2\n2 4 5\n3 4 8\n", sampleOutput: "0 3 1 8\n",
            problems: [ProblemRef(code: "ccc15s4", name: "Convex Hull"),
                       ProblemRef(code: "ccc23s4", name: "Minimum Cost Roads")]
        ),
        Algorithm(
            id: "bellman-ford", name: "Bellman-Ford", category: .graphs, level: .s4,
            time: "O(N · M)",
            summary: "Shortest paths that allow negative edges, and detects negative cycles.",
            notes: ["Relax every edge N−1 times; if anything still improves, there's a negative cycle",
                    "Only use when there are negative weights (it's much slower than Dijkstra)"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, m;
                cin >> n >> m;
                vector<tuple<int, int, ll>> edges(m);    // directed a -> b with weight w
                for (auto& [a, b, w] : edges) cin >> a >> b >> w;

                const ll INF = LLONG_MAX / 4;
                vector<ll> dist(n + 1, INF);
                dist[1] = 0;
                for (int it = 0; it < n - 1; it++)
                    for (auto [a, b, w] : edges)
                        if (dist[a] != INF && dist[a] + w < dist[b]) dist[b] = dist[a] + w;

                for (auto [a, b, w] : edges)
                    if (dist[a] != INF && dist[a] + w < dist[b]) {
                        cout << "NEGATIVE CYCLE\n";
                        return 0;
                    }

                for (int i = 1; i <= n; i++) {
                    if (dist[i] == INF) cout << "INF";
                    else cout << dist[i];
                    cout << (i == n ? "\n" : " ");
                }
                return 0;
            }
            """#,
            sampleInput: "4 5\n1 2 4\n1 3 5\n3 2 -3\n2 4 2\n3 4 4\n", sampleOutput: "0 2 5 4\n",
            problems: []
        ),
        Algorithm(
            id: "floyd-warshall", name: "Floyd-Warshall", category: .graphs, level: .s4,
            time: "O(N³)",
            summary: "Shortest distance between every pair of nodes. Use it when N ≤ about 400.",
            notes: ["The k loop (middle node) must be the OUTERMOST loop"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, m, q;
                cin >> n >> m >> q;
                const ll INF = LLONG_MAX / 4;
                vector<vector<ll>> d(n + 1, vector<ll>(n + 1, INF));
                for (int i = 1; i <= n; i++) d[i][i] = 0;
                for (int i = 0; i < m; i++) {
                    int a, b;
                    ll w;
                    cin >> a >> b >> w;
                    d[a][b] = min(d[a][b], w);
                    d[b][a] = min(d[b][a], w);
                }

                for (int k = 1; k <= n; k++)
                    for (int i = 1; i <= n; i++)
                        for (int j = 1; j <= n; j++)
                            if (d[i][k] + d[k][j] < d[i][j]) d[i][j] = d[i][k] + d[k][j];

                while (q--) {
                    int a, b;
                    cin >> a >> b;
                    cout << (d[a][b] >= INF ? -1 : d[a][b]) << "\n";
                }
                return 0;
            }
            """#,
            sampleInput: "3 3 2\n1 2 5\n2 3 2\n1 3 9\n1 3\n3 1\n", sampleOutput: "7\n7\n",
            problems: []
        ),
        Algorithm(
            id: "kruskal", name: "Kruskal's MST (with DSU)", category: .graphs, level: .s4,
            time: "O(M log M)",
            summary: "Minimum total weight to connect all nodes: take cheapest edges that join two components.",
            notes: ["Fewer than N−1 edges used means the graph is disconnected",
                    "Max spanning tree: sort in descending order instead"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            vector<int> parent, sz;

            int find(int x) {
                while (parent[x] != x) x = parent[x] = parent[parent[x]];
                return x;
            }

            bool unite(int a, int b) {
                a = find(a), b = find(b);
                if (a == b) return false;
                if (sz[a] < sz[b]) swap(a, b);
                parent[b] = a;
                sz[a] += sz[b];
                return true;
            }

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, m;
                cin >> n >> m;
                vector<tuple<ll, int, int>> edges(m);    // (w, a, b)
                for (auto& [w, a, b] : edges) cin >> a >> b >> w;
                sort(edges.begin(), edges.end());

                parent.resize(n + 1);
                iota(parent.begin(), parent.end(), 0);
                sz.assign(n + 1, 1);

                ll total = 0;
                int used = 0;
                for (auto [w, a, b] : edges)
                    if (unite(a, b)) {
                        total += w;
                        used++;
                    }
                cout << (used == n - 1 ? total : -1) << "\n";
                return 0;
            }
            """#,
            sampleInput: "4 5\n1 2 1\n2 3 4\n1 3 3\n3 4 2\n2 4 5\n", sampleOutput: "6\n",
            problems: [ProblemRef(code: "ccc17s4", name: "Minimum Cost Flow"),
                       ProblemRef(code: "ccc18s5", name: "Maximum Strategic Savings")]
        ),
        Algorithm(
            id: "dsu", name: "Union-Find (DSU)", category: .structures, level: .s4,
            time: "≈ O(1) per operation",
            summary: "Merge groups and ask \"are a and b in the same group?\" quickly.",
            notes: ["Path compression + union by size together make it nearly constant time",
                    "Can't split groups. For deletions, process the queries in reverse"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            vector<int> parent, sz;

            int find(int x) {
                while (parent[x] != x) x = parent[x] = parent[parent[x]];
                return x;
            }

            void unite(int a, int b) {
                a = find(a), b = find(b);
                if (a == b) return;
                if (sz[a] < sz[b]) swap(a, b);
                parent[b] = a;
                sz[a] += sz[b];
            }

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, q;
                cin >> n >> q;
                parent.resize(n + 1);
                iota(parent.begin(), parent.end(), 0);
                sz.assign(n + 1, 1);

                while (q--) {
                    char op;
                    int a, b;
                    cin >> op >> a >> b;
                    if (op == 'U') unite(a, b);
                    else cout << (find(a) == find(b) ? "YES" : "NO") << "\n";
                }
                return 0;
            }
            """#,
            sampleInput: "5 4\nU 1 2\nQ 1 2\nU 2 3\nQ 1 4\n", sampleOutput: "YES\nNO\n",
            problems: [ProblemRef(code: "ccc17s4", name: "Minimum Cost Flow")]
        ),
        Algorithm(
            id: "topo-sort", name: "Topological Sort (Kahn)", category: .graphs, level: .s4,
            time: "O((N + M) log N)",
            summary: "Order tasks so every prerequisite comes first; also detects cycles.",
            notes: ["A plain queue gives any valid order; the min-heap gives the smallest one",
                    "DP on a DAG (count paths, longest path) runs in this order"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, m;
                cin >> n >> m;
                vector<vector<int>> adj(n + 1);
                vector<int> indeg(n + 1, 0);
                for (int i = 0; i < m; i++) {
                    int a, b;                            // a must come before b
                    cin >> a >> b;
                    adj[a].push_back(b);
                    indeg[b]++;
                }

                priority_queue<int, vector<int>, greater<>> pq;
                for (int i = 1; i <= n; i++)
                    if (indeg[i] == 0) pq.push(i);
                vector<int> order;
                while (!pq.empty()) {
                    int u = pq.top();
                    pq.pop();
                    order.push_back(u);
                    for (int v : adj[u])
                        if (--indeg[v] == 0) pq.push(v);
                }

                if ((int)order.size() < n) {
                    cout << "CYCLE\n";
                    return 0;
                }
                for (int i = 0; i < n; i++) cout << order[i] << (i + 1 == n ? "\n" : " ");
                return 0;
            }
            """#,
            sampleInput: "5 4\n1 2\n1 3\n3 4\n2 4\n", sampleOutput: "1 2 3 4 5\n",
            problems: [ProblemRef(code: "ccc07s4", name: "Waterpark")]
        ),
        Algorithm(
            id: "tree-diameter", name: "Tree DFS: Diameter", category: .graphs, level: .s4,
            time: "O(N)",
            summary: "Longest path in a tree: go to the farthest node from any node, then the farthest from there.",
            notes: ["A tree with N nodes has exactly N−1 edges and no cycles",
                    "Iterative traversal avoids stack overflow on long chains"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            int n;
            vector<vector<int>> adj;

            // Returns (farthest node, distance) from start.
            pair<int, int> farthest(int start) {
                vector<int> dist(n + 1, -1);
                vector<int> st = {start};
                dist[start] = 0;
                int best = start;
                while (!st.empty()) {
                    int u = st.back();
                    st.pop_back();
                    if (dist[u] > dist[best]) best = u;
                    for (int v : adj[u])
                        if (dist[v] == -1) {
                            dist[v] = dist[u] + 1;
                            st.push_back(v);
                        }
                }
                return {best, dist[best]};
            }

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                cin >> n;
                adj.assign(n + 1, {});
                for (int i = 0; i < n - 1; i++) {
                    int a, b;
                    cin >> a >> b;
                    adj[a].push_back(b);
                    adj[b].push_back(a);
                }
                int a = farthest(1).first;
                cout << farthest(a).second << "\n";
                return 0;
            }
            """#,
            sampleInput: "5\n1 2\n1 3\n3 4\n4 5\n", sampleOutput: "4\n",
            problems: [ProblemRef(code: "ccc16s3", name: "Phonomenal Reviews")]
        ),
        Algorithm(
            id: "knapsack", name: "0/1 Knapsack DP", category: .dp, level: .s4,
            time: "O(n · W)",
            summary: "Best total value of items with total weight ≤ W, each item used at most once.",
            notes: ["Loop capacity DOWNWARD for 0/1; upward gives unlimited copies",
                    "Pattern for most DP: define dp[state], base case, transition, answer"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n, W;
                cin >> n >> W;
                vector<ll> best(W + 1, 0);           // best[c] = max value with capacity c
                for (int i = 0; i < n; i++) {
                    int w;
                    ll v;
                    cin >> w >> v;
                    for (int c = W; c >= w; c--)
                        best[c] = max(best[c], best[c - w] + v);
                }
                cout << best[W] << "\n";
                return 0;
            }
            """#,
            sampleInput: "4 7\n1 1\n3 4\n4 5\n5 7\n", sampleOutput: "9\n",
            problems: []
        ),
        Algorithm(
            id: "grid-dp", name: "Grid DP: Counting Paths", category: .dp, level: .s4,
            time: "O(R · C)",
            summary: "Number of right/down paths through a grid with blocked cells, mod 10⁹+7.",
            notes: ["dp[r][c] = dp[r-1][c] + dp[r][c-1]: each cell depends on its top and left",
                    "Same shape works for min-cost / max-score paths"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;
            const ll MOD = 1'000'000'007;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int R, C;
                cin >> R >> C;
                vector<string> g(R);
                for (auto& row : g) cin >> row;

                vector<vector<ll>> dp(R, vector<ll>(C, 0));
                if (g[0][0] != '#') dp[0][0] = 1;
                for (int r = 0; r < R; r++)
                    for (int c = 0; c < C; c++) {
                        if (g[r][c] == '#') { dp[r][c] = 0; continue; }
                        if (r > 0) dp[r][c] = (dp[r][c] + dp[r - 1][c]) % MOD;
                        if (c > 0) dp[r][c] = (dp[r][c] + dp[r][c - 1]) % MOD;
                    }
                cout << dp[R - 1][C - 1] << "\n";
                return 0;
            }
            """#,
            sampleInput: "3 3\n...\n.#.\n...\n", sampleOutput: "2\n",
            problems: []
        ),
        Algorithm(
            id: "lis", name: "Longest Increasing Subsequence", category: .dp, level: .s4,
            time: "O(n log n)",
            summary: "Length of the longest strictly increasing subsequence.",
            notes: ["lower_bound → strictly increasing; upper_bound → non-decreasing",
                    "tails is not the subsequence itself, only its length is meaningful"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int n;
                cin >> n;
                vector<int> tails;                   // tails[k] = smallest end of an increasing run of length k+1
                for (int i = 0; i < n; i++) {
                    int x;
                    cin >> x;
                    auto it = lower_bound(tails.begin(), tails.end(), x);
                    if (it == tails.end()) tails.push_back(x);
                    else *it = x;
                }
                cout << tails.size() << "\n";
                return 0;
            }
            """#,
            sampleInput: "8\n10 9 2 5 3 7 101 18\n", sampleOutput: "4\n",
            problems: []
        ),

        // MARK: - Beyond (S5 / bonus)
        Algorithm(
            id: "fenwick", name: "Fenwick Tree (BIT)", category: .structures, level: .beyond,
            time: "O(log n) per operation",
            summary: "Point updates and range sums in O(log n).",
            notes: ["1-indexed: index 0 would loop forever"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int n;
            vector<ll> bit;

            void add(int i, ll v) { for (; i <= n; i += i & -i) bit[i] += v; }
            ll sum(int i) { ll s = 0; for (; i > 0; i -= i & -i) s += bit[i]; return s; }

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int q;
                cin >> n >> q;
                bit.assign(n + 1, 0);
                for (int i = 1; i <= n; i++) {
                    ll x;
                    cin >> x;
                    add(i, x);
                }
                while (q--) {
                    int type;
                    cin >> type;
                    if (type == 1) {                 // 1 i v : a[i] += v
                        int i; ll v;
                        cin >> i >> v;
                        add(i, v);
                    } else {                         // 2 l r : sum of a[l..r]
                        int l, r;
                        cin >> l >> r;
                        cout << sum(r) - sum(l - 1) << "\n";
                    }
                }
                return 0;
            }
            """#,
            sampleInput: "5 3\n1 2 3 4 5\n2 1 5\n1 3 10\n2 2 4\n", sampleOutput: "15\n19\n",
            problems: [ProblemRef(code: "ds1", name: "Binary Indexed Tree Test")]
        ),
        Algorithm(
            id: "segment-tree", name: "Segment Tree (Range Min)", category: .structures, level: .beyond,
            time: "O(log n) per operation",
            summary: "Range minimum with point updates; swap min for max/sum/gcd as needed.",
            notes: ["This iterative version queries the half-open range [l, r)",
                    "Range updates need lazy propagation (rare at S4)"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;
            using ll = long long;

            int n;
            vector<ll> t;

            void update(int i, ll v) {                   // a[i] = v, 0-indexed
                for (t[i += n] = v; i > 1; i >>= 1) t[i >> 1] = min(t[i], t[i ^ 1]);
            }

            ll query(int l, int r) {                     // min of a[l..r), 0-indexed
                ll res = LLONG_MAX;
                for (l += n, r += n; l < r; l >>= 1, r >>= 1) {
                    if (l & 1) res = min(res, t[l++]);
                    if (r & 1) res = min(res, t[--r]);
                }
                return res;
            }

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int q;
                cin >> n >> q;
                t.assign(2 * n, LLONG_MAX);
                for (int i = 0; i < n; i++) {
                    ll x;
                    cin >> x;
                    update(i, x);
                }
                while (q--) {
                    int type, a, b;
                    cin >> type >> a >> b;
                    if (type == 1) update(a - 1, b);            // 1 i v : a[i] = v
                    else cout << query(a - 1, b) << "\n";       // 2 l r : min of a[l..r]
                }
                return 0;
            }
            """#,
            sampleInput: "5 3\n5 3 8 6 1\n2 1 3\n1 2 9\n2 1 3\n", sampleOutput: "3\n5\n",
            problems: [ProblemRef(code: "ccc19s4", name: "Tourism")]
        ),
        Algorithm(
            id: "lca", name: "LCA (Binary Lifting)", category: .graphs, level: .beyond,
            time: "O(N log N) build, O(log N) query",
            summary: "Lowest common ancestor and the distance between any two tree nodes.",
            notes: ["dist(a, b) = depth[a] + depth[b] − 2·depth[lca(a, b)]",
                    "LOG must satisfy 2^LOG > N"],
            cpp: #"""
            #include <bits/stdc++.h>
            using namespace std;

            const int LOG = 18;
            int n;
            vector<vector<int>> adj;
            vector<array<int, LOG>> up;
            vector<int> depth;

            int lca(int a, int b) {
                if (depth[a] < depth[b]) swap(a, b);
                for (int k = LOG - 1; k >= 0; k--)
                    if (depth[a] - (1 << k) >= depth[b]) a = up[a][k];
                if (a == b) return a;
                for (int k = LOG - 1; k >= 0; k--)
                    if (up[a][k] != up[b][k]) a = up[a][k], b = up[b][k];
                return up[a][0];
            }

            int main() {
                ios::sync_with_stdio(false);
                cin.tie(nullptr);

                int q;
                cin >> n >> q;
                adj.assign(n + 1, {});
                for (int i = 0; i < n - 1; i++) {
                    int a, b;
                    cin >> a >> b;
                    adj[a].push_back(b);
                    adj[b].push_back(a);
                }

                up.assign(n + 1, {});
                depth.assign(n + 1, 0);
                vector<int> order = {1};
                vector<bool> seen(n + 1, false);
                seen[1] = true;
                up[1][0] = 1;
                for (int i = 0; i < (int)order.size(); i++) {     // BFS from the root
                    int u = order[i];
                    for (int v : adj[u])
                        if (!seen[v]) {
                            seen[v] = true;
                            up[v][0] = u;
                            depth[v] = depth[u] + 1;
                            order.push_back(v);
                        }
                }
                for (int k = 1; k < LOG; k++)
                    for (int v = 1; v <= n; v++) up[v][k] = up[up[v][k - 1]][k - 1];

                while (q--) {
                    int a, b;
                    cin >> a >> b;
                    cout << depth[a] + depth[b] - 2 * depth[lca(a, b)] << "\n";
                }
                return 0;
            }
            """#,
            sampleInput: "5 2\n1 2\n1 3\n3 4\n3 5\n4 5\n2 4\n", sampleOutput: "2\n3\n",
            problems: []
        ),
    ]
}
