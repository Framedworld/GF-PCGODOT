// Copyright 2026 Framedworld. Licensed under the Apache License, Version 2.0.
#include "loom_point_index.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>
#include <limits>

using namespace godot;

namespace {

// Sort key for one coordinate. NaN sorts after every number so that the
// ordering stays total and std::nth_element is well defined.
inline real_t sort_key(real_t p_value) {
	return std::isnan(p_value) ? std::numeric_limits<real_t>::infinity() : p_value;
}

inline real_t distance_sq(const Vector3 &p_a, const Vector3 &p_b) {
	const real_t dx = p_a.x - p_b.x;
	const real_t dy = p_a.y - p_b.y;
	const real_t dz = p_a.z - p_b.z;
	return dx * dx + dy * dy + dz * dz;
}

} // namespace

void LoomPointIndex::_bind_methods() {
	ClassDB::bind_method(D_METHOD("build", "points"), &LoomPointIndex::build);
	ClassDB::bind_method(D_METHOD("size"), &LoomPointIndex::size);
	ClassDB::bind_method(D_METHOD("nearest", "position"), &LoomPointIndex::nearest);
	ClassDB::bind_method(D_METHOD("nearest_many", "positions"), &LoomPointIndex::nearest_many);
}

void LoomPointIndex::build(const PackedVector3Array &p_points) {
	const int64_t count = p_points.size();
	points.assign(p_points.ptr(), p_points.ptr() + count);
	slots.resize(count);
	for (int64_t i = 0; i < count; ++i) {
		slots[i] = static_cast<int32_t>(i);
	}
	branches.clear();
	if (count > 0) {
		branches.reserve(static_cast<size_t>(count / (LEAF_CAPACITY / 2) + 2));
		grow(0, static_cast<int32_t>(count));
	}
}

int LoomPointIndex::size() const {
	return static_cast<int>(points.size());
}

// Builds the branch covering slots [p_first, p_last) and returns its index.
int32_t LoomPointIndex::grow(int32_t p_first, int32_t p_last) {
	const int32_t self = static_cast<int32_t>(branches.size());
	branches.emplace_back();
	branches[self].first = p_first;
	branches[self].last = p_last;
	if (p_last - p_first <= LEAF_CAPACITY) {
		return self;
	}

	// Split across the axis the points are most spread along.
	Vector3 lo = points[slots[p_first]];
	Vector3 hi = lo;
	for (int32_t s = p_first + 1; s < p_last; ++s) {
		const Vector3 &p = points[slots[s]];
		for (int a = 0; a < 3; ++a) {
			const real_t v = sort_key(p[a]);
			if (v < sort_key(lo[a])) {
				lo[a] = p[a];
			}
			if (v > sort_key(hi[a])) {
				hi[a] = p[a];
			}
		}
	}
	int axis = 0;
	real_t widest = -1;
	for (int a = 0; a < 3; ++a) {
		const real_t spread = sort_key(hi[a]) - sort_key(lo[a]);
		if (spread > widest) { // false for NaN spread (inf - inf): axis keeps its value
			widest = spread;
			axis = a;
		}
	}

	const int32_t middle = p_first + (p_last - p_first) / 2;
	const std::vector<Vector3> &pts = points;
	std::nth_element(slots.begin() + p_first, slots.begin() + middle, slots.begin() + p_last,
			[&pts, axis](int32_t p_a, int32_t p_b) {
				const real_t ka = sort_key(pts[p_a][axis]);
				const real_t kb = sort_key(pts[p_b][axis]);
				return ka < kb || (ka == kb && p_a < p_b);
			});

	const real_t split = points[slots[middle]][axis];
	const int32_t low = grow(p_first, middle);
	const int32_t high = grow(middle, p_last);
	Branch &b = branches[self];
	b.axis = static_cast<uint8_t>(axis);
	b.split = split;
	b.low = low;
	b.high = high;
	return self;
}

void LoomPointIndex::descend(int32_t p_branch, const Vector3 &p_query, Best &r_best) const {
	const Branch &b = branches[p_branch];
	if (b.low < 0) {
		for (int32_t s = b.first; s < b.last; ++s) {
			const int32_t index = slots[s];
			const real_t d = distance_sq(p_query, points[index]);
			if (d < r_best.distance_sq || (d == r_best.distance_sq && index < r_best.index)) {
				r_best.distance_sq = d;
				r_best.index = index;
			}
		}
		return;
	}

	const real_t offset = p_query[b.axis] - b.split;
	const bool query_is_low = offset < 0;
	descend(query_is_low ? b.low : b.high, p_query, r_best);
	// Every point on the far side is at least |offset| away along this axis.
	// "<=" keeps equally distant points in play for the lowest-index rule, and
	// the negated test also visits the far side when the offset is NaN.
	if (!(offset * offset > r_best.distance_sq)) {
		descend(query_is_low ? b.high : b.low, p_query, r_best);
	}
}

int LoomPointIndex::nearest(const Vector3 &p_position) const {
	if (branches.empty()) {
		return -1;
	}
	Best best = { std::numeric_limits<real_t>::infinity(), std::numeric_limits<int32_t>::max() };
	descend(0, p_position, best);
	return best.index == std::numeric_limits<int32_t>::max() ? -1 : best.index;
}

PackedInt32Array LoomPointIndex::nearest_many(const PackedVector3Array &p_positions) const {
	PackedInt32Array found;
	const int64_t count = p_positions.size();
	found.resize(count);
	int32_t *out = found.ptrw();
	const Vector3 *queries = p_positions.ptr();
	for (int64_t i = 0; i < count; ++i) {
		out[i] = nearest(queries[i]);
	}
	return found;
}
